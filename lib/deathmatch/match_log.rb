require 'time'
require_relative 'match_log_storage'
require_relative 'bot_levels'

module GameRoomDeathmatch
  class MatchLog
    EVENT_LIMIT = 5000
    PENDING_LIMIT = 64
    attr_reader :storage

    def initialize(program:, match_id:, viewer:, initial_players:, clock:, storage: nil, server_started_at: nil)
      @clock, @started = clock, clock.call
      @storage = storage || MatchLogStorage.new(program, clock: clock)
      @recording_id = "#{Time.now.utc.iso8601(6)}-#{$$}-#{object_id}"
      @initial_players = initial_players.dup
      @next_seat = @initial_players.length
      @server_started_at = server_started_at.to_i if server_started_at.to_i > 0
      @document = {'schema_version' => 1, 'header' => {'match_id' => match_id, 'viewer' => viewer,
        'observed_start_at' => Time.now.utc.iso8601,
        'started_at' => @server_started_at && Time.at(@server_started_at).utc.iso8601},
        'events' => [], 'coverage' => {'complete_replay' => true},
        'host_observations' => {}}
      @damage = {'dealt' => Array.new(8, 0), 'taken' => Array.new(8, 0)}
      @pending, @sources, @last_events = {}, Array.new(8) { {} }, []
      @recorded_events = {}
      @last_event_count = 0
    end

    def observe(replay, owner:, host:)
      return if @closed || @failed || !replay.respond_to?(:accepted_events)
      state = replay.state
      @document['header'].merge!('mode' => state[:options]['mode'], 'map' => state[:options]['map'],
        'options' => copy(state[:options]), 'owner' => owner, 'local_role' => host ? 'host' : 'guest')
      @document['coverage']['live_from_start'] = state[:kill_sequence] == 0 if @document['roster'].nil?
      @document['initial_roster'] ||= roster(@initial_players, state, initial: true)
      @document['roster'] = roster(replay.players, state)
      changed = append_events(replay.accepted_events)
      @document['final'] = copy(state.slice(:scores, :deaths, :lives, :round_scores, :round, :round_phase, :kill_sequence, :active, :teams))
      @document['final']['finished'] = replay.finished?
      @document['final']['winner'] = replay.winner if replay.respond_to?(:winner)
      if replay.finished? && @server_started_at && (ended = replay.accepted_events.last&.[]('created_at')).to_i > 0
        @document['header']['server_ended_at'] = Time.at(ended.to_i).utc.iso8601
        @document['header']['match_duration_seconds'] = ended.to_i - @server_started_at
      end
      round_boundary = [state[:round], state[:round_phase]]
      round_ended = @round_boundary != round_boundary &&
        (state[:round_phase] == :intermission || @round_boundary && state[:round].to_i > @round_boundary.first.to_i)
      flush('round_end') if round_ended
      flush('finished') if replay.finished? && (!@finished || changed)
      flush('periodic') if changed && !round_ended && !replay.finished?
      @round_boundary, @finished = round_boundary, replay.finished?
    rescue StandardError => error
      disable(error)
    end

    def attach_engine(engine)
      return if @closed || @engine.equal?(engine)
      @engine.match_log = nil if @engine&.respond_to?(:match_log=)
      @engine = engine
      @sources = Array.new(8) { {} }
      @pending.clear
      engine.match_log = self if engine.respond_to?(:match_log=) && !@failed
    end

    def damage(engine, source, victim, amount, before, weapon)
      return if @closed || @failed
      weapon ||= engine.send(:weapon, source).id
      @damage['dealt'][source] += amount
      @damage['taken'][victim] += amount
      @sources[victim][source] = @sources[victim].fetch(source, 0) + amount
      @document['host_observations'][@recording_id] = @damage
      return unless engine.players[victim].health == 0
      @pending.shift while @pending.length >= PENDING_LIMIT
      @pending[engine.kill_sequence + 1] = {'killer' => source, 'victim' => victim, 'weapon' => weapon,
        'killer_health' => engine.players[source].health, 'victim_health_before' => before,
        'victim_health_after' => engine.players[victim].health, 'damage' => amount,
        'damage_sources' => engine.damage_sources(victim), 'life_damage' => @sources[victim].dup,
        'observed_seconds' => @clock.call - @started, 'engine_seconds' => engine.elapsed_time}
    rescue StandardError => error
      disable(error)
    end

    def respawn(seat)
      @sources[seat] = {}
    end

    def flush(reason = 'closed')
      return if @failed || !@document['final']
      @ended_elapsed ||= @clock.call - @started if %w[finished closed disabled].include?(reason)
      @document['header'].merge!('duration_seconds' => @ended_elapsed || @clock.call - @started, 'saved_at' => Time.now.utc.iso8601(6),
        'flush_reason' => reason)
      @document['header']['ended_at'] ||= Time.now.utc.iso8601 if %w[finished closed disabled].include?(reason)
      snapshot = copy(@document.reject { |key, _| key == 'events' })
      snapshot['events'] = @document['events'].dup.freeze
      @storage.submit(snapshot, periodic: reason == 'periodic')
    rescue StandardError => error
      disable(error)
    end

    def close(reason = 'closed')
      return if @closed
      @closed = true
      @engine.match_log = nil if @engine&.respond_to?(:match_log=)
      @engine = nil
      flush(reason)
    end

    private

    def copy(value); JSON.parse(JSON.generate(value)); end

    def freeze_record(value)
      case value
      when Hash then value.each_value { |item| freeze_record(item) }
      when Array then value.each { |item| freeze_record(item) }
      end
      value.freeze
    end

    def roster(players, state, initial: false)
      players.each_with_index.map do |name, seat|
        bot = GameRoomParticipants.bot?(name)
        {'seat' => seat, 'name' => name, 'bot' => bot,
          'bot_level' => bot ? BotLevels.for_participant(state[:options], name) : nil,
          'profession' => initial ? (bot || state[:options]['deathmatch_professions'] != 1 ? 'soldier' : nil) : state[:professions]&.[](seat),
          'team' => initial ? nil : state[:teams]&.[](seat), 'active' => initial || state[:active]&.[](seat) != false}
      end
    end

    def append_events(events)
      signatures = events.first(EVENT_LIMIT).map { |event| event_signature(event) }
      changed = events.length != @last_event_count || signatures != @last_events
      return false if !changed && @observed_replay
      historical = !@observed_replay
      prefix = signatures.length >= @last_events.length && @last_events.each_with_index.all? do |previous, index|
        previous.first(4) == signatures[index].first(4)
      end
      unless prefix
        @document['events'].clear
        @document['coverage']['replay_changed'] = true
        @last_events = []
        @next_seat = @initial_players.length
        @recorded_events.each_value { |row| @pending.delete(row['seq']) if row['action'] == 'dm_kill' }
        historical = true
      end
      row_index = 0
      signatures.each_with_index do |signature, index|
        event = events[index]
        next unless event['action'].to_s.start_with?('dm_')
        if index >= @last_events.length
          @document['events'] << event_record(event, historical: historical)
        elsif signature != @last_events[index]
          row = @document['events'][row_index].dup
          record_event_time(row, event)
          @document['events'][row_index] = remember_event(@last_events[index].first(4).freeze, freeze_record(row))
        end
        row_index += 1
      end
      if events.length > EVENT_LIMIT
        @document['coverage']['event_cap_hit'] = true
        @document['coverage']['complete_replay'] = false
      end
      @last_events = signatures.each_with_index.map do |signature, index|
        signature == @last_events[index] ? @last_events[index] : freeze_record(copy(signature))
      end
      @last_event_count = events.length
      @observed_replay = true
      changed
    end

    def event_signature(event)
      [(event['__id'] || event['id']).to_i, (event['actor'] || event['__insertion_user']).to_s,
        event['action'].to_s, event['value'].to_s, event['created_at'].to_i.positive? ? event['created_at'].to_i : nil]
    end

    def record_event_time(row, event)
      row.delete('created_at')
      row.delete('match_seconds')
      if @server_started_at && event['created_at'].to_i > 0
        row['match_seconds'] = event['created_at'].to_i - @server_started_at
        row['created_at'] = event['created_at'].to_i
      end
    end

    def event_record(event, historical:)
      action, value = event.values_at('action', 'value')
      row = {'event_id' => event['__id'] || event['id'], 'action' => action, 'value' => value,
        'actor' => (event['actor'] || event['__insertion_user']).to_s,
        'observed_seconds' => historical ? nil : @clock.call - @started}
      record_event_time(row, event)
      case action
      when 'dm_kill'
        row['seq'], row['killer'], row['victim'] = value.split(':').map(&:to_i)
        extra = @pending.delete(row['seq'])
        row['host'] = extra if extra && extra.values_at('killer', 'victim') == row.values_at('killer', 'victim')
      when 'dm_join'
        data = value.start_with?('[') ? JSON.parse(value) : nil
        row['seat'], row['name'] = data ? data.values_at(1, 2) : [@next_seat, value]
        @next_seat = [@next_seat, row['seat'] + 1].max
      when 'dm_leave', 'dm_bot', 'dm_score_reset'
        row['seat'] = value.split(':')[1].to_i
      when 'dm_round_start', 'dm_round_end'
        row['round'] = value.split(':').first.to_i
      when 'dm_profession'
        data = JSON.parse(value)
        row['seat'], row['profession'] = data.values_at(0, 3)
      end
      retain_event_record(row)
    end

    def retain_event_record(row)
      row = copy(row)
      identity = [row['event_id'].to_i, row['actor'], row['action'].to_s, row['value'].to_s].freeze
      if previous = @recorded_events[identity]
        row['observed_seconds'] = previous['observed_seconds']
        row['host'] ||= previous['host'] if previous['host']
      end
      remember_event(identity, freeze_record(row))
    end

    def remember_event(identity, row)
      @recorded_events.shift if !@recorded_events.key?(identity) && @recorded_events.length >= EVENT_LIMIT
      @recorded_events[identity] = row
    end

    def disable(error)
      @failed = true
      @engine.match_log = nil if @engine&.respond_to?(:match_log=)
      @storage.cancel
      Log.warning("Deathmatch match log disabled: #{error.class}") if defined?(Log)
    rescue StandardError
      nil
    end
  end
end
