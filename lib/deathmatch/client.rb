require 'digest'
require_relative 'engine'
require_relative 'maps'
require_relative 'custom_maps'
require_relative 'doors'
require_relative 'presents'
require_relative 'weapons'
require_relative 'rounds_client'
require_relative 'seat_joining'
require_relative 'profession_client'
require_relative 'character_voice_client'
require_relative 'projectile_client'
require_relative 'match_log_client'
require_relative 'progression_client'
require_relative 'hill_client'
require_relative '../realtime/event_channel'
require_relative '../realtime/progress'
require_relative '../realtime/task_ui'
require_relative '../realtime/table_control'
require_relative '../game_room_localization'

module GameRoomDeathmatch
  using GameRoomLocalization::Translations
  class Channel < GameRoomRealtime::EventChannel
    def take_packets
      packets = super.to_a
      packets.concat((@aux_packets || {}).values)
      @aux_packets = {}
      packets
    end

    def reconnect(reason: nil)
      @aux_packets = @aux_sequences = nil
      super
    end

    def close
      @aux_packets = @aux_sequences = nil
      super
    end

    private

    def attach(session)
      @aux_packets = @aux_sequences = nil
      super
    end

    def receive_message(session, kind, message)
      return super unless kind == :unreliable && !host?
      return if @closed || @reconnect_requested || !@session.equal?(session)
      sender = message.sender.user.to_s
      return unless sender.casecmp?(@owner) && authorized?(sender)
      packet = GameRoomRealtime::Protocol.decode(message.data, match: @match, epoch: @epoch)
      action = packet&.dig('d', 'action')
      return super unless packet && packet['k'] == 'state' && %w[loot arrows combat voices].include?(action)
      @aux_sequences ||= {}
      @aux_packets ||= {}
      return if packet['n'] <= @aux_sequences.fetch(action, -1)
      @aux_sequences[action] = packet['n']
      @aux_packets[action] = [sender.downcase, packet]
    end
  end

  # Host authority adds guest-to-host latency and does not prevent a dishonest host.
  class Client
    include GameRoomRealtime::TableControl
    include GameRoomRealtime::ProgressClient
    include RoundsClient
    include SeatJoining
    include ProfessionClient
    include CharacterVoiceClient
    include ProjectileClient
    include MatchLogClient
    include ProgressionClient
    include HillClient
    SEND_INTERVAL = 0.05
    DIALECT = 'deathmatch-2'.freeze
    INPUT_TIMEOUT = 0.3
    STREAM_TIMEOUT = 2.0
    MAX_PLAYERS = 8
    LIFE_COMMANDS = (%w[fire fire_release jump weapon_previous weapon_next ability_left ability_right] + Weapons::KEY_SELECT_COMMANDS.keys).freeze
    COMMANDS = (LIFE_COMMANDS + %w[reload turn_left turn_right]).freeze
    FRAME_COMMANDS = (%w[reload turn_left turn_right jump weapon_previous weapon_next ability_left ability_right] + Weapons::KEY_SELECT_COMMANDS.keys).freeze
    NEUTRAL = {forward: 0, strafe: 0, turn: 0, fire: false}.freeze
    attr_reader :engine, :snapshot, :paused

    def initialize(program, game, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) },
        channel_factory: nil, audio: nil, transport: nil, engine_factory: nil, bot_factory: nil)
      @program, @game, @clock, @activity_transport = program, game, clock, transport
      @channel_factory = channel_factory || ->(**args) { Channel.new(**args) }
      require_relative 'engine' unless engine_factory
      require_relative 'bot' unless bot_factory
      require_relative 'audio' unless audio
      @engine_factory = engine_factory || ->(**args) { Engine.new(**args) }
      @bot_factory = bot_factory || method(:build_bot)
      @audio = audio || Audio.new(program, clock: clock)
      @paused, @closed = true, false
      @sequence = @event_sequence = 0
      @generation = 1
      reset_fire_schedule
      @inputs, @input_sequences, @event_sequences = {}, {}, {}
      @pending_joins, @pending_kills = [], []
      @next_send = 0.0
    end

    def bind_screen(session_id:, table_id:, owner:, viewer:, members:)
      @profession_request = nil
      @activity_table, @activity_session = table_id, session_id
      @owner, @viewer, @members_provider = owner.to_s, viewer.to_s, members
      @match = Digest::SHA256.hexdigest("GameRoom:deathmatch:#{table_id}:#{session_id}")[0, 24]
      @base_match = @match
      @connection_started = @clock.call
      @last_reconnect = -10.0
      @channel = @channel_factory.call(program: @program, match: @match, owner: @owner,
        viewer: @viewer, clock: @clock, members: members)
      @channel.enable_events(DIALECT, routing: :owner)
    end

    def start
      register_ping_channel
      @audio.load
      start_progress
      true
    end

    # Cleanup can run before bind_screen, including a failed startup.
    def host?; !@owner.nil? && !@viewer.nil? && @owner.casecmp?(@viewer); end
    def refresh_due?; false; end
    def action(_selection, _replay, _viewer); false; end
    def error(_status); end
    def automatic_error(_status); end
    def event(_event, _before, _after, _viewer, _repository); end
    def context_data
      return {} if @closed || @control_ready == false || @replay&.finished?
      prune_joins
      kill = @pending_kills.first if host?
      join = @pending_joins.first
      join = nil unless @replay && @game.join_choice(@replay, join)
      {'deathmatch_join' => (host? ? join : nil), 'deathmatch_members' => (host? ? @members_provider.call&.dup : nil),
        'deathmatch_kill' => progression_kill(kill)}.merge(round_context).merge(profession_context).merge(progression_context).merge(hill_context)
    end
    def after_events(replay, viewer, context:); before_wait(replay, viewer); end

    def before_wait(replay, viewer)
      roster = replay.players.map { |name| name.to_s.downcase }
      raise ArgumentError, 'invalid Deathmatch roster' unless roster.length.between?(2, MAX_PLAYERS) && roster.uniq.length == roster.length
      previous = @players&.map { |name| name.to_s.downcase }
      seat_change = synchronize_seats(replay)
      if previous && previous != roster
        clear_loot(reset_sequence: true)
        if roster.first(previous.length) != previous && !seat_change
          @engine = nil
          @pending_kills.clear
          @generation += 1 if host?
          reset_fire_schedule
          @audio.reset
          invalidate_input
        end
        @next_send = 0.0
        unless host?
          @snapshot = nil
          @snapshot_at = nil
          @connection_started = @clock.call
          @surface.present(nil, _('Waiting for the host.')) if @surface
        end
      end
      @replay, @players = replay, replay.players.dup
      synchronize_round(replay)
      @map = map_for_options(replay.state[:options])
      @doors = Doors.new(@map) unless @doors_map.equal?(@map)
      @doors_map = @map
      @audio.map = @map if @audio.respond_to?(:map=)
      @teams = replay.state[:teams]
      @audio.teams = @teams if @audio.respond_to?(:teams=)
      @audio.professions = replay.state[:professions] if @audio.respond_to?(:professions=)
      @pending_kills.reject! { |kill| kill[:id] <= replay.state[:kill_sequence].to_i }
      prune_joins
      @join_requested = false if @game.active_player_index(replay, @viewer)
      @roster = roster_identity
      @side = @game.active_player_index(replay, viewer)
      @side = nil if @side && bot_seat?(@players[@side])
      synchronize_character_voices
      @channel.configure_p2p(replay.state[:options])
      @channel.enable_events(DIALECT, routing: :owner)
      @channel.required_members = host? ? [] : [@owner]
      if host? && !@engine
        @engine = @engine_factory.call(player_count: @players.length, scores: replay.state[:scores],
          deaths: replay.state[:deaths], kill_sequence: replay.state[:kill_sequence], map: @map, seed: @match.to_i(16))
        @bots = @players.each_index.select { |seat| bot_seat?(@players[seat]) }.to_h { |seat| [seat, @bot_factory.call(seat)] }
        @snapshot = @engine.snapshot
      end
      if host? && @engine
        (@players.length - @engine.players.length).times { @engine.add_player }
        configure_engine_seats(replay)
        @snapshot = @engine.snapshot
      end
      @snapshot = round_snapshot(@snapshot)
      synchronize_match_log(replay)
      synchronize_progression(replay)
      synchronize_hill(replay)
      if replay.finished?
        clear_loot(reset_sequence: true)
        @paused = true
        detach_view(preserve_death: true)
        unregister_ping_channel
        @channel.close
      end
    end

    def attach_view(form, surface)
      return if @form.equal?(form) && @surface.equal?(surface) && @timer
      detach_view(preserve_death: true)
      return unless surface.respond_to?(:present) && @replay && !@replay.finished?
      @form, @surface = form, surface
      refresh_preferences
      @surface.activate_input if @surface.respond_to?(:activate_input)
      @surface.on_deathmatch_command = method(:local_command) if @surface.respond_to?(:on_deathmatch_command=)
      @progress.attach(@form)
      @timer = @progress.timer
      present
    end

    def detach_view(preserve_death: false)
      release_guest_fire
      @progress&.detach
      @surface.on_deathmatch_command = nil if @surface.respond_to?(:on_deathmatch_command=)
      @surface.deactivate_input if @surface.respond_to?(:deactivate_input)
      @surface.clear_input if @surface.respond_to?(:clear_input)
      @form.delete_timer(@timer) if @form && @timer
      @timer = @form = @surface = nil
      @input_enabled, @last_frame = false, nil
      @audio.silence(preserve_death: preserve_death)
    end

    def tick
      return if @closed
      @audio.tick
      return if !@replay || @replay.finished?
      connected = @connected || @channel.connected?
      @channel.tick
      @connected = @channel.connected?
      invalidate_input if connected && !@connected
    end

    def frame
      return if @closed || !@replay || @replay.finished?
      tick
      now = @clock.call
      synchronize_epoch
      receive_packets(now)
      queue_progression_kills(@engine.drain_kills) if host? && @engine
      check_connection(now)
      announce_initial_round(now)
      synchronize_life
      elapsed = @last_frame ? [[now - @last_frame, 0].max, 0.1].min : 0
      @last_frame = now
      @paused = @control_ready == false || round_paused? || (host? ? final_kill_pending? || !host_ready? : !fresh_snapshot?(now) || @remote_paused)
      expire_held_attacks(now, all: @paused) if host?
      input = local_input
      if !@paused && !@side.nil?
        degrees = input[:aim]
        if finite?(degrees, -360, 360) && degrees != 0
          if host?
            @engine.aim(@side, degrees)
          elsif @aim[0] < GameRoomRealtime::Protocol::MAX_SEQUENCE
            @aim = [@aim[0] + 1, (@aim[1] + degrees) % 360.0]
          else
            recover('DeathmatchSequenceExhausted')
          end
        end
        commands = Array(input[:commands]).first(3)
        commands.each do |command|
          next unless FRAME_COMMANDS.include?(command)
          if host?
            @engine.command(@side, command)
          else
            body = {'action' => 'command', 'g' => @generation, 'r' => @roster, 'command' => command}
            body['aim'], body['life'] = @aim, @aim_life if LIFE_COMMANDS.include?(command)
            emit_event(body)
          end
        end
      end
      guest_fire(input) unless host?
      frame_aim_target = nil
      if @engine && !@paused
        inputs = @side.nil? ? {} : {@side => input}
        @inputs.each do |name, (at, controls)|
          seat = human_seat(name)
          next unless seat && current_life?(seat, controls[:life]) && now - at <= INPUT_TIMEOUT
          held = @held_attacks[name]
          inputs[seat] = controls.merge(fire: !!(held && held[3] == controls[:press] && controls[:held]))
        end
        @bots.each { |seat, bot| inputs[seat] = bot.input(@engine, elapsed) }
        @engine.step(elapsed, inputs: inputs, aim_seat: @aim_feedback_enabled == false ? nil : @side)
        frame_aim_target = @engine.frame_aim_target
        progression_activity(elapsed, inputs)
        advance_hill(elapsed)
        queue_progression_kills(@engine.drain_kills)
        @paused = true if final_kill_pending?
        @snapshot = round_snapshot(@engine.snapshot)
      end
      if @join_requested && now >= @next_join.to_f && @channel.connected?
        emit_event('action' => 'join')
        @next_join = now + 1.0
      end
      urgent_arrow_state
      send_state(now, input)
      send_profession_request unless host?
      send_voice_preference
      present(frame_aim_target: frame_aim_target)
    end

    def network_task_ui(**options)
      GameRoomRealtime::TaskUI.new(**options, clock: @clock, tick: -> {
        unless GameRoomRealtime::TaskUI.updates_form?(options[:ui], @form)
          begin
            @network_wait = true
            progress_frame
          ensure
            @network_wait = false
          end
        end
      })
    end

    def show_settings
      return if @settings_open || @closed
      opened_here = @settings_open = true
      @surface.clear_input if @surface.respond_to?(:clear_input)
      release_guest_fire
      @program.send(:show_deathmatch_settings, tick: -> { progress_frame }, clock: @clock)
      refresh_match_log_setting
    ensure
      if opened_here
        @settings_open = false
        @input_enabled = false
        @surface.clear_input if @surface.respond_to?(:clear_input)
        refresh_preferences
      end
    end

    def close
      return if @closed
      @match_log&.close
      @closed = true
      clear_loot(reset_sequence: true)
      unregister_ping_channel
      @progress&.close
      detach_view
      @channel&.close
      @audio.close
    end

    private

    def map_for_options(options)
      return Maps.fetch(options['map']) unless CustomMaps.custom?(options['map'])
      key = [options['map'], options[GameRoomSessionContent::OPTION_KEY]]
      return @custom_map if @custom_map_key == key
      map = CustomMaps.resolve(options)
      @custom_map_key = key.map { |item| item.dup.freeze }.freeze
      @custom_map = map
    end

    def refresh_preferences
      return if @closed
      values = @program.send(:deathmatch_preferences) if @program.respond_to?(:deathmatch_preferences, true)
      @aim_feedback_enabled = !values.is_a?(Hash) || values.fetch('aim_assist', true) != false
      @surface.apply_preferences(values) if @surface.respond_to?(:apply_preferences)
      @audio.refresh_preferences if @audio.respond_to?(:refresh_preferences)
      @voice_preferences = CharacterVoices.normalize(values.is_a?(Hash) ? values['character_voices'] : nil)
      synchronize_character_voices
    end

    def reset_table_control
      clear_loot(reset_sequence: true)
      @pending_activity = @activity_roster = nil
      @engine = @snapshot = @replay = @epoch = nil
      @round_number = @round_restart_at = nil
      @seat_revision = nil
      @pending_joins.clear
      @profession_requests = {}
      @voice_choices = {}
      @voice_assignment_signature = nil
      @next_profession = 0.0
      @pending_kills.clear
      @inputs.clear
      @input_sequences.clear
      @event_sequences.clear
      @sequence = @event_sequence = 0
      @generation = 1
      reset_fire_schedule
      @next_send = 0.0
      @connection_started = @clock.call
      @last_reconnect = -10.0
      @connected = false
      invalidate_input
      @audio.reset
    end

    def reset_fire_schedule
      expire_held_attacks(@clock.call, all: true) if @held_attacks
      @held_attacks = {}
      @fire_sequence = 0
      @fire_press = nil
      @aim = [0, 0.0]
      @aim_life = nil
      @received_aim = {}
    end

    def synchronize_life
      return if @side.nil? || !@snapshot
      life = host? ? @engine.players[@side].deaths : @snapshot['p'][@side][9]
      return if life == @aim_life
      release_guest_fire
      @aim_life, @aim = life, [0, 0.0]
      @fire_sequence, @input_enabled = 0, false
    end

    def invalidate_input
      release_guest_fire
      expire_held_attacks(@clock.call, all: true) if host?
      clear_loot
      @inputs.clear
      @input_enabled, @last_frame, @snapshot_at = false, nil, nil
      @paused = true
      @surface.clear_input if @surface.respond_to?(:clear_input)
      @audio.silence(preserve_death: true)
    end

    def host_ready?
      return false unless tournament_players_present?
      @channel.connected? || @players.all? { |name| bot_seat?(name) || name.to_s.casecmp?(@viewer) }
    end

    def tournament_players_present?
      return true unless @replay&.state&.[](:tournament_match)
      members = @members_provider.call
      members.is_a?(Array) && @players.all? { |name| GameRoomParticipants.includes?(members, name) }
    end

    def waiting_status
      return '' unless @paused
      tournament_players_present? ? _('Waiting for the host.') : _('Waiting for players.')
    end

    def final_kill_pending?
      return true if hill_finished_pending?
      return true if host? && @replay && @game.departure_action(@replay, @members_provider.call)
      return true if host? && !@pending_joins.empty?
      return true if @replay && @game.pending_score_reset(@replay.state)
      return round_paused? || @engine.round_complete? if @round_number && @engine
      return false if @pending_kills.empty? || !@engine || !@replay
      options = @replay.state[:options]
      return false if options['mode'] == 'hill'
      limit = (@teams ? options.fetch('team_frag_limit', options['frag_limit']) : options['frag_limit']).to_i
      kills = @engine.players.map { |player| player.kills.to_i }
      totals = @teams ? kills.each_index.group_by { |seat| @teams[seat] }.map { |_, seats| seats.sum { |seat| kills[seat] } } : kills
      limit.positive? && totals.max.to_i >= limit
    end

    def check_connection(now)
      return if host? || !@channel.connected?
      at = @snapshot_at || @connection_started
      recover('DeathmatchSnapshotTimeout') if now - at > STREAM_TIMEOUT
    end

    def recover(reason)
      invalidate_input
      return if @clock.call - @last_reconnect < 2.0
      @last_reconnect = @connection_started = @clock.call
      @channel.reconnect(reason: reason)
    end

    def local_input
      active = !@paused && !@background_input && !@network_wait && !@settings_open && @control_ready != false && @surface &&
        @surface.input_active?(@form) && !@side.nil?
      allowed = active && @input_enabled
      @input_enabled = active
      unless allowed
        if @surface.respond_to?(:idle_input)
          retain = !@background_input && !@network_wait && !@settings_open && @control_ready != false &&
            (!@paused || round_paused?)
          @surface.idle_input(@form, retain_mouse: retain)
        elsif @surface.respond_to?(:clear_input)
          @surface.clear_input
        end
        return NEUTRAL
      end
      @surface.input(@form)
    end

    def synchronize_epoch
      return unless @channel.epoch && @channel.epoch != @epoch
      @epoch = @channel.epoch
      clear_loot(reset_sequence: true)
      reset_fire_schedule
      @sequence = @event_sequence = 0
      @input_sequences.clear
      @event_sequences.clear
      @inputs.clear
      invalidate_input
      @connection_started = @clock.call
      @next_send = 0.0
    end

    def member(name)
      @members_provider.call.to_a.first(32).find { |candidate| candidate.to_s.casecmp?(name.to_s) && !bot_seat?(candidate) }
    end

    def human_seat(name)
      return unless member(name)
      seat = @game.active_player_index(@replay, name)
      seat if seat && !bot_seat?(@players[seat])
    end

    def packet_valid?(packet, kind)
      packet.is_a?(Hash) && @epoch && packet['m'] == @match && packet['e'] == @epoch &&
        packet['v'] == GameRoomRealtime::Protocol::VERSION && packet['k'] == kind &&
        [packet['n'], packet['a']].all? { |value| sequence?(value) } && packet['d'].is_a?(Hash) &&
        JSON.generate(packet).bytesize <= GameRoomRealtime::Protocol::MAX_BYTES
    rescue JSON::GeneratorError, ArgumentError
      false
    end

    def keys?(value, expected)
      value.is_a?(Hash) && value.length == expected.length && value.keys.all? { |key| expected.include?(key) }
    end

    def sequence?(value)
      value.is_a?(Integer) && value.between?(0, GameRoomRealtime::Protocol::MAX_SEQUENCE)
    end

    def receive_packets(now)
      names = @members_provider.call.to_a.first(32).map { |name| name.to_s.downcase }
      @event_sequences.delete_if { |name, _| !names.include?(name) }
      @input_sequences.delete_if { |name, _| host? ? !human_seat(name) : !name.casecmp?(@owner) }
      @inputs.delete_if { |name, _| !human_seat(name) }
      @channel.take_packets.each do |sender, packet|
        if host?
          receive_input(sender, packet, now)
          next
        end
        if packet.is_a?(Hash) && packet['d'].is_a?(Hash) && packet['d']['action'] == 'loot'
          receive_loot(sender, packet, now)
        elsif packet.is_a?(Hash) && packet.dig('d', 'action') == 'arrows'
          receive_arrows(sender, packet, now)
        elsif packet.is_a?(Hash) && packet.dig('d', 'action') == 'combat'
          receive_combat(sender, packet, now)
        elsif packet.is_a?(Hash) && packet.dig('d', 'action') == 'voices'
          receive_voice_roster(sender, packet)
        else
          receive_snapshot(sender, packet, now)
        end
      end
      @channel.take_events.each { |sender, packet| receive_guest_event(sender, packet) if host? }
    end

    def receive_input(sender, packet, now)
      return unless @control_ready != false && human_seat(sender) && !sender.to_s.casecmp?(@viewer) && packet_valid?(packet, 'input')
      body = packet['d']
      seat = human_seat(sender)
      return unless aim_body?(body, %w[g i r f]) && body.key?('aim') && body['g'] == @generation && body['r'] == @roster
      return unless current_life?(seat, body['life'])
      trigger = body['f']
      return unless trigger.is_a?(Array) && trigger.length == 2 && sequence?(trigger[0]) &&
        [true, false].include?(trigger[1]) && (trigger[0] > 0 || trigger[1] == false)
      values = body['i']
      return unless values.is_a?(Array) && values.length == 3 && values.all? { |v| finite?(v, -1, 1) }
      name = sender.to_s.downcase
      return unless packet['n'] > @input_sequences.fetch(name, -1)
      @input_sequences[name] = packet['n']
      receive_aim(name, seat, body['aim'])
      @inputs[name] = [now, {forward: values[0], strafe: values[1], turn: values[2],
        life: body['life'], press: trigger[0], held: trigger[1]}]
    end

    def receive_snapshot(sender, packet, now)
      return unless sender.to_s.casecmp?(@owner) && member(sender) && packet_valid?(packet, 'state')
      body = packet['d']
      return unless keys?(body, %w[action g paused r state]) && body['action'] == 'snapshot' &&
        sequence?(body['g']) && body['g'] >= @generation && body['r'] == @roster &&
        [true, false].include?(body['paused']) && valid_snapshot?(body['state'])
      name = sender.to_s.downcase
      return unless packet['n'] > @input_sequences.fetch(name, -1)
      @input_sequences[name] = packet['n']
      @doors.apply_state(body['state']['d']) if body['state'].key?('d')
      if !fresh_snapshot?(now) || body['g'] != @generation
        @surface.present(nil, _('Waiting for the host.')) if @surface
        @audio.reset
        @audio_floor = body['state']['fx'].map(&:first).max || 0
        @input_enabled = false
      end
      reset_fire_schedule if body['g'] != @generation
      @generation = body['g']
      @snapshot, @snapshot_at, @remote_paused = round_snapshot(body['state']), now, body['paused']
      merge_loot(now)
      merge_combat(now)
    end

    def receive_loot(sender, packet, now)
      return unless sender.to_s.casecmp?(@owner) && member(sender) && packet_valid?(packet, 'state')
      body = packet['d']
      return unless keys?(body, %w[action g r loot]) && body['action'] == 'loot' &&
        sequence?(body['g']) && body['g'] >= @generation && body['r'] == @roster && valid_loot?(body['loot'])
      return unless packet['n'] > (@loot_sequence || -1)
      @loot_sequence = packet['n']
      @loot_state, @loot_generation, @loot_roster, @loot_epoch, @loot_at = body['loot'].dup.freeze, body['g'], body['r'], @epoch, now
      merge_loot(now)
    end

    def valid_loot?(value)
      return false unless value.is_a?(String) && value.ascii_only? && value.bytesize <= Presents::MAX_SLOTS * Presents::CODE_WIDTH + 1
      Presents.decode(value, @map)
      true
    rescue ArgumentError
      false
    end

    def merge_loot(now)
      return unless @snapshot && !host?
      if @loot_state && @loot_generation == @generation && @loot_roster == @roster && @loot_epoch == @epoch &&
          now >= @loot_at && now - @loot_at <= STREAM_TIMEOUT
        @snapshot = @snapshot.merge('l' => @loot_state) unless @snapshot['l'] == @loot_state
      else
        @snapshot = @snapshot.reject { |key, _| key == 'l' } if @snapshot.key?('l')
      end
    end

    def clear_loot(reset_sequence: false)
      clear_voice_roster(reset_sequence: reset_sequence)
      clear_arrows(reset_sequence: reset_sequence)
      clear_combat(reset_sequence: reset_sequence)
      @loot_state = @loot_generation = @loot_roster = @loot_epoch = @loot_at = nil
      @loot_sequence = nil if reset_sequence
      @snapshot = @snapshot.reject { |key, _| key == 'l' } if !host? && @snapshot&.key?('l')
    end

    def receive_guest_event(sender, packet)
      return unless member(sender) && !sender.to_s.casecmp?(@viewer) && packet_valid?(packet, 'event')
      body = packet['d']
      return receive_profession(sender, packet) if body['action'] == 'profession'
      return receive_voice_preference(sender, packet) if body['action'] == 'voice'
      join = body == {'action' => 'join'}
      seat = human_seat(sender)
      command = aim_body?(body, %w[action command g r]) && body['action'] == 'command' &&
        body['g'] == @generation && body['r'] == @roster && seat &&
        COMMANDS.include?(body['command']) &&
        (!LIFE_COMMANDS.include?(body['command']) || body.key?('aim')) &&
        (!body['aim'] || current_life?(seat, body['life']))
      return unless join || command
      name = sender.to_s.downcase
      return unless packet['n'] > @event_sequences.fetch(name, -1)
      @event_sequences[name] = packet['n']
      if join
        queue_join(sender)
      elsif body['command'] == 'fire_release'
        @held_attacks.delete(name)
        @engine.command(seat, 'fire_release')
      elsif !final_kill_pending? && @control_ready != false && host_ready?
        offset = body['aim'] ? receive_aim(name, seat, body['aim']) : 0.0
        if body['command'] == 'fire' && body['aim']
          @engine.command(seat, 'fire', aim_offset: offset)
          @held_attacks[name] = [seat, body['life'], @clock.call, packet['n']]
        else
          @engine.command(seat, body['command'])
        end
      end
    end

    def aim_body?(body, keys)
      return true if keys?(body, keys)
      value = body['aim']
      keys?(body, keys + %w[aim life]) && sequence?(body['life']) && value.is_a?(Array) && value.length == 2 &&
        sequence?(value[0]) && finite?(value[1], 0, 360) && value[1] < 360
    end

    def current_life?(seat, life)
      player = @engine&.players&.[](seat)
      player && player.health > 0 && player.deaths == life
    end

    def receive_aim(name, seat, value)
      life = @engine.players[seat].deaths
      received = @received_aim[name]
      previous = received && received[0] == life ? received[1] : [0, 0.0]
      return value[1] - previous[1] unless value[0] > previous[0]
      if !final_kill_pending? && host_ready? && @engine.aim(seat, value[1] - previous[1])
        @received_aim[name] = [life, value.dup]
      end
      0.0
    end

    def prune_joins
      @pending_joins.reject! do |name|
        !member(name) || (@replay && @game.active_player_index(@replay, name))
      end
      @pending_joins.reject! { |name| @replay && @game.join_choice(@replay, name).nil? }
    end

    def queue_join(sender)
      prune_joins
      name = member(sender)&.to_s
      return false unless name && !name.empty? && name.length <= 64 && name == name.strip &&
        !/[[:cntrl:]]/.match?(name) && !human_seat(name) &&
        @pending_joins.length < MAX_PLAYERS && @game.join_choice(@replay, name)
      @pending_joins << name unless @pending_joins.any? { |pending| pending.casecmp?(name) }
      true
    end

    def local_command(command, target = nil)
      return progression_description if command == 'progression'
      return choose_profession(target) if command == 'profession'
      return locate(target) if command == 'locate'
      return announce_weapon(target) if command == 'weapon_name'
      return announce_weapon(target, interrupt: true) if command == 'weapon_name_switch'
      if command == 'hrtf'
        return :unavailable if @closed || !@audio.respond_to?(:toggle_hrtf)
        return @audio.toggle_hrtf
      end
      return false if @closed || !@replay || @replay.finished? || command != 'join' || @side || !member(@viewer)
      return queue_join(@viewer) if host?
      return false if @game.join_choice(@replay, @viewer).nil?
      @join_requested, @next_join = true, @clock.call + 1.0
      emit_event('action' => 'join')
      true
    end

    def locate(target)
      return false if @closed || !@snapshot || @side.nil? || !target.is_a?(Integer) || !@audio.respond_to?(:locate)
      @audio.locate(target)
    end

    def announce_weapon(id, interrupt: false)
      return false if @closed || @side.nil? || !@audio.respond_to?(:announce_weapon)
      if @program.respond_to?(:deathmatch_preferences, true)
        return false if @program.send(:deathmatch_preferences)['weapon_name_voice'] == 'speech'
      end
      return @audio.announce_weapon(id, interrupt: true) == true if interrupt
      @audio.announce_weapon(id) == true
    end

    def expire_held_attacks(now, all: false)
      @held_attacks.delete_if do |name, (seat, life, at, press)|
        received_at, controls = @inputs[name]
        same_life = controls && controls[:life] == life
        last = same_life ? [at, received_at].max : at
        released = same_life && controls[:press] >= press && (controls[:press] != press || !controls[:held])
        expired = all || human_seat(name) != seat || !current_life?(seat, life) || released || now - last > INPUT_TIMEOUT
        @engine.command(seat, 'fire_release') if expired && @engine && current_life?(seat, life)
        expired
      end
    end

    # A reliable edge preserves short taps. Replaceable input only sustains an
    # already accepted press; weapon cadence belongs to the authoritative engine,
    # not a FIFO containing every shot. Release also travels in replaceable input.
    def guest_fire(input)
      unless input[:fire] && !@paused && !@side.nil?
        release_guest_fire
        return
      end
      return if @fire_press
      body = {'action' => 'command', 'g' => @generation, 'r' => @roster, 'command' => 'fire',
        'aim' => @aim, 'life' => @aim_life}
      if emit_event(body)
        @fire_press = [@aim_life, @aim.dup]
        @fire_sequence = @event_sequence
      end
    end

    def release_guest_fire
      press, @fire_press = @fire_press, nil
      return unless press && @channel && !host?
      emit_event('action' => 'command', 'g' => @generation, 'r' => @roster, 'command' => 'fire_release',
        'aim' => press[0] == @aim_life ? @aim : press[1], 'life' => press[0])
    end

    def emit_event(body)
      return false unless @epoch && @channel.connected?
      if @event_sequence >= GameRoomRealtime::Protocol::MAX_SEQUENCE
        recover('DeathmatchSequenceExhausted')
        return false
      end
      @event_sequence += 1
      data = encode_packet(body, kind: 'event', sequence: @event_sequence)
      queued = @channel.send_event(data)
      recover('DeathmatchEventNotQueued') unless queued
      queued
    end

    def encode_packet(body, kind:, sequence:)
      if body['action'] == 'snapshot'
        state = body['state']
        compact = ->(row) { row.map { |v| v.is_a?(Float) ? v.round(Engine::WIRE_PRECISION) : v } }
        rows = state['p'].map(&compact)
        rows.each { |row| row[2] %= 360 }
        wire_state = {'p' => rows, 'fx' => state['fx'].map(&compact), 'k' => state['k']}
        wire_state['d'] = state['d'] if state.key?('d')
        body = body.merge('state' => wire_state)
      end
      loop do
        begin
          return GameRoomRealtime::Protocol.encode(match: @match, epoch: @epoch,
            sequence: sequence, kind: kind, body: body)
        rescue ArgumentError
          raise unless body['action'] == 'snapshot' && !body['state']['fx'].empty?
          effects = body['state']['fx']
          effects.delete_at(effects.index { |row| row[1] == 'ricochet' } || 0)
        end
      end
    end

    def finite?(value, low, high)
      value.is_a?(Numeric) && value.real? && value.finite? && value.between?(low, high)
    end

    def valid_snapshot?(state)
      return false unless state.is_a?(Hash) && (state.keys - %w[fx k p d l c a]).empty? && %w[fx k p].all? { |key| state.key?(key) } && sequence?(state['k']) &&
        state['k'] >= @replay.state[:kill_sequence].to_i && state['p'].is_a?(Array) &&
        state['p'].length == @players.length && state['p'].length.between?(2, MAX_PLAYERS)
      return false if state.key?('d') && !@doors.valid_state?(state['d'])
      return false if state.key?('l') && !valid_loot?(state['l'])
      return false if state.key?('a') && !valid_arrows?(state['a'])
      return false unless state['p'].all? do |row|
        row.is_a?(Array) && [10, 12, 15].include?(row.length) && @map.contains?(row[0], row[1]) &&
          finite?(row[2], 0, 360) && row[2] < 360 && row[3].is_a?(Integer) && row[3].between?(0, row.length == 15 ? 2_147_483_647 : 100) &&
          (row.length == 15 ? valid_inventory?(row) : row[4].is_a?(Integer) && row[4].between?(0, Engine::MAGAZINE_SIZE)) &&
          row[5..7].all? { |v| finite?(v, 0, 60) } && row[8..9].all? { |v| sequence?(v) } &&
          (row.length == 10 || row[10..11].all? { |v| finite?(v, 0, 60) })
      end
      valid_combat_state?(state) && state['fx'].is_a?(Array) && state['fx'].length <= 32 && state['fx'].all? do |fx|
        fx.is_a?(Array) && fx.length == 6 && sequence?(fx[0]) && fx[1].is_a?(String) &&
          fx[2].is_a?(Integer) && fx[2].between?(0, @players.length - 1) &&
          @map.contains?(fx[3], fx[4]) &&
          valid_effect_target?(fx[1], fx[5])
      end
    end

    def valid_inventory?(row)
      id, clips, mask = row.values_at(12, 13, 14)
      return false unless id.is_a?(Integer) && id.between?(0, Weapons::DATA.length - 1) && mask.is_a?(Integer) &&
        mask.between?(1, (1 << Weapons::DATA.length) - 1) && (mask & (1 << id)) != 0 && row[4].is_a?(Integer) && clips.is_a?(Integer)
      weapon = Weapons.fetch(id)
      weapon.fire_mode == :melee ? row[4] == -1 && clips == -1 :
        row[4].between?(0, id == 13 ? 2_147_483_647 : [weapon.magazine_size, weapon.initial_ammo].max) && clips.between?(1, 2_147_483_647)
    end

    def valid_effect_target?(kind, target)
      case kind
      when 'ricochet'
        target.is_a?(Integer) && target.between?(1, 10)
      when 'door_open', 'door_close'
        target.is_a?(Integer) && target.between?(0, @doors.definitions.length - 1)
      when 'health_take'
        target.nil?
      when 'weapon_take', 'ammo_take', 'weapon_draw'
        target.is_a?(Integer) && target.between?(0, Weapons::DATA.length - 1)
      when 'loot_spawn'
        target.is_a?(Integer) && target.between?(0, Presents.count(@map) - 1)
      else
        known = %w[spawn step land jump bump boundary shot hit knife_hit death reload empty charge dodge rage entrench stun
          poison_tick poison_apply poison_cure poison_end poison_expired bow_ready arrow_damage].include?(kind) ||
          kind.match?(/\A(?:shot|reload|empty|swing)_(?:[1-9]|1[0-6])\z/)
        known && (target.nil? || target.is_a?(Integer) && target.between?(0, @players.length - 1))
      end
    end

    def fresh_snapshot?(now)
      @channel.connected? && @snapshot_at && now - @snapshot_at <= STREAM_TIMEOUT && now >= @snapshot_at
    end

    def send_state(now, input)
      return unless @epoch && @channel.connected? && now >= @next_send
      @next_send = now + SEND_INTERVAL
      return unless host? || (!@side.nil? && fresh_snapshot?(now))
      if @sequence >= GameRoomRealtime::Protocol::MAX_SEQUENCE - (host? ? 1 : 0)
        recover('DeathmatchSequenceExhausted')
        return
      end
      send_voice_roster if host?
      @sequence += 1
      if host?
        body = {'action' => 'snapshot', 'g' => @generation, 'r' => @roster, 'paused' => @paused, 'state' => @snapshot}
        @channel.send(encode_packet(body, kind: 'state', sequence: @sequence))
        send_combat
        send_arrows
        if @snapshot.key?('l')
          if @sequence >= GameRoomRealtime::Protocol::MAX_SEQUENCE
            recover('DeathmatchSequenceExhausted')
            return
          end
          @sequence += 1
          loot = {'action' => 'loot', 'g' => @generation, 'r' => @roster, 'loot' => @snapshot['l']}
          @channel.send(encode_packet(loot, kind: 'state', sequence: @sequence))
        end
      else
        values = [:forward, :strafe, :turn].map { |key| input.fetch(key, 0) }
        body = {'g' => @generation, 'r' => @roster, 'i' => values,
          'aim' => @aim, 'life' => @aim_life, 'f' => [@fire_sequence, !@fire_press.nil?]}
        @channel.send(GameRoomRealtime::Protocol.encode(match: @match, epoch: @epoch,
          sequence: @sequence, kind: 'input', body: body))
      end
    end

    def present(frame_aim_target: nil)
      return unless @snapshot
      present_progression
      merge_loot(@clock.call)
      merge_arrows(@clock.call)
      merge_combat(@clock.call)
      synchronize_character_voices
      @surface.aim_map = @map if @surface.respond_to?(:aim_map=)
      @surface.aim_approximate = !host? if @surface.respond_to?(:aim_approximate=)
      @audio.aim_approximate = !host? if @audio.respond_to?(:aim_approximate=)
      @surface.present(@snapshot, waiting_status) if @surface
      audio_snapshot = @surface.respond_to?(:aim_snapshot) ? @surface.aim_snapshot : @snapshot
      audio_snapshot = audio_snapshot.merge('fx' => audio_snapshot['fx'].select { |fx| fx[0] > @audio_floor }) if @audio_floor && !host?
      ready = @control_ready != false && (host? ? host_ready? : fresh_snapshot?(@clock.call))
      saving_kill = ready && @snapshot['k'] > @replay.state[:kill_sequence].to_i
      @audio.update(audio_snapshot, viewer: @side, paused: @paused && !saving_kill, radar_paused: @paused,
        frame_aim_target: frame_aim_target)
    end
  end
end
