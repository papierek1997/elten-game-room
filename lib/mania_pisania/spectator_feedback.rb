# encoding: UTF-8
require_relative '../game_participants'
require_relative '../game_content'
require_relative '../realtime/event_channel'
require_relative 'survival_stream'

module GameRoomTyping
  # Live audio cues for table observers. This lane carries no results, typing
  # settings or private drafts, and never writes an event to LiveSessions.
  class SpectatorFeedback
    CHANNEL_INTERVAL = 0.04
    INTERVAL = 0.08
    RESYNC_INTERVAL = 3.0
    TAIL = 2.0
    TEXT_BYTES = 320
    BATCH_BYTES = 900
    BATCH_SIZE = 12
    QUEUE_LIMIT = 48
    HELP_TIMEOUT = 4.0
    HELP_INTERVAL = 0.18
    HELP_PARTS = 24
    HELP_TEXT_BYTES = HELP_PARTS * TEXT_BYTES
    HELP_COMMANDS = %w[typing_spell typing_word_rest typing_sentence typing_status].freeze
    ECHO_KINDS = %w[character word dots].freeze
    PRIVATE_TEXTS = %w[own local pasted].freeze

    class Channel < GameRoomRealtime::EventChannel
      def initialize(audience:, **options)
        super(**options)
        @audience = audience
        enable_events('typing-observer-1', routing: :peers)
      end

      def listeners
        connected? ? event_targets.map { |member| [member.user.downcase, member.id.to_s] } : []
      end

      private

      def event_targets(session = @session)
        audience = @audience.call
        super.select { |member| audience.include?(member.user.downcase) }
      end

      # Spectators can leave without stalling delivery to the remaining ones.
      def required_names(_targets = nil); []; end
    end

    def self.available?(replay)
      options = replay.state[:options] || {}
      return true unless options['variant'] == 'free' && PRIVATE_TEXTS.include?(options['text'])
      return true if options['text'] == 'pasted' && replay.table_public
      options['text'] != 'own' && replay.players.length > 1 && !!replay.state[:shared_text]
    end

    attr_reader :perspective

    def initialize(program:, table_id:, session_id:, owner:, viewer:, members:, clock:, channel_factory: nil)
      @program, @identity, @owner, @viewer = program, [table_id, session_id], owner, viewer.to_s
      @members, @clock = members, clock
      @channel_factory = channel_factory || Channel.method(:new)
      @players, @audience, @pending, @listeners = [], [], [], []
      @answers, @question_after = [], {}
      @prompts, @soundtracks = {}, {}
      @prompt_id = @last_prompt_id = @last_music_id = 0
    end

    def update_control(session)
      owner = session['__table_owner'] || @owner
      epoch = session['__control_epoch']
      suspended = session['__frozen'] || session['__aborted'] || session['__control_ready'] == false
      if owner != @owner || epoch != @control_epoch || suspended
        close
        @active = @live = @tail_until = @soundtrack = nil
      end
      @owner, @control_epoch, @suspended = owner, epoch, suspended
    end

    def update(replay)
      state = replay.state
      allowed = !@suspended && !state[:saving] && self.class.available?(replay)
      if @round != state[:round]
        @round = state[:round]
        @latest_prompt = nil
        @soundtrack = nil
        @active = @tail_until = @next_snapshot = nil
        @pending.clear
        clear_help
        clear_observed_prompts
      end
      @players = GameRoomParticipants.humans(replay.players)
      @player = GameRoomParticipants.includes?(@players, @viewer)
      @finished = state[:results].keys
      active = allowed && state[:phase] == :active
      @tail_until = @clock.call + TAIL if @active && allowed && !active
      @active = active
      @tail_until = nil if @active || !allowed
      @soundtrack = nil unless @active
      @live = allowed && state[:phase] != :finished
      close unless @live || @tail_until
      select_player unless GameRoomParticipants.includes?(@players, @perspective)
    end

    def publishing?
      @active && @player && !@listeners.empty?
    end

    def record(kind, value = nil)
      return unless @active && @player
      event = case kind
      when 'prompt'
        @soundtrack = nil
        @prompt_id += 1
        @latest_prompt = [kind, @prompt_id, bounded_text(value)]
      when *ECHO_KINDS then [kind, bounded_text(value)]
      when 'error' then [kind, value]
      when 'music'
        @soundtrack = [@prompt_id, *value, @clock.call]
        music_event(@soundtrack)
      when 'finish'
        @latest_prompt = @soundtrack = nil
        [kind]
      end
      return unless event && publishing?
      @pending.shift if @pending.length >= QUEUE_LIMIT
      @pending << event
    end

    def observe_player(index)
      return unless observing? && @players[index]
      @help = nil
      @perspective = @players[index]
      key = @perspective.downcase
      @last_prompt_id = @prompts[key]&.first.to_i
      @last_music_id = @soundtracks[key]&.first.to_i
      @perspective
    end

    def current_prompt
      return unless observing?
      @prompts[@perspective.to_s.downcase]&.last
    end

    def current_music
      return unless observing?
      soundtrack = @soundtracks[@perspective.to_s.downcase]
      music_event(soundtrack).drop(2) if soundtrack
    end

    def listening?
      observing? && @channel&.connected?
    end

    def observing?
      @active && !@player && @audience.include?(@viewer.downcase)
    end

    def request_help(command)
      return false unless observing? && @perspective && HELP_COMMANDS.include?(command)
      now = @clock.call
      @help_id = [@help_id.to_i + 1, (now * 1_000_000).to_i].max
      @help = {id: @help_id, player: @perspective, expires: now + HELP_TIMEOUT, parts: [],
        question: ['ask', @perspective, @help_id, command]}
      true
    end

    def reply_help(recipient, id, value)
      return unless @active && @player && @audience.include?(recipient) && value
      parts = help_parts(value)
      # Each observer only waits for their latest request. Never queue a
      # partial response or let a long sentence overflow the shared buffer.
      @answers.delete_if { |answer| answer[1] == recipient }
      return if @answers.length + parts.length > QUEUE_LIMIT
      parts.each_with_index do |part, index|
        @answers << ['answer', recipient, id, index, index == parts.length - 1, part]
      end
    end

    def tick
      now = @clock.call
      return if @next_tick && now < @next_tick
      @next_tick = now + CHANNEL_INTERVAL
      @tail_until = nil if @tail_until && now >= @tail_until
      @help = nil if @help && now >= @help[:expires]
      return close unless @live || @tail_until
      refresh_audience
      return close if @audience.empty?
      @channel ||= open_channel
      @channel.tick
      connection = @channel.epoch if @channel.connected?
      if connection != @connection
        clear_observed_prompts
        @connection = connection
      end
      publish(now) if @active || (@player && @tail_until)
      @channel.take_events.each do |sender, packet|
        next unless @active || @tail_until
        body = packet.fetch('d')
        next unless body['round'] == @round
        if @player
          receive_question(sender, body, now) { |question| yield 'question', question }
        else
          receive(sender, body) { |kind, value| yield kind, value }
        end
      end
    end

    def close
      @channel&.close
      @channel = nil
      @pending.clear
      clear_help
      @listeners = []
      clear_observed_prompts
      @next_send = @next_snapshot = @epoch = @connection = nil
    end

    private

    def clear_help
      @help = nil
      @answers.clear
      @question_after.clear
    end

    def clear_observed_prompts
      @prompts.clear
      @soundtracks.clear
      @last_prompt_id = @last_music_id = 0
    end

    def select_player
      @perspective = GameRoomParticipants.excluding(@players, @finished).first || @players.first
      @last_prompt_id = @last_music_id = 0
    end

    def refresh_audience
      members = GameRoomParticipants.humans(@members.call)
      @audience = GameRoomParticipants.excluding(members, @players).map(&:downcase).freeze
      @prompts.delete_if { |sender, _| !GameRoomParticipants.includes?(@players, sender) }
      @soundtracks.delete_if { |sender, _| !@prompts.key?(sender) }
      @question_after.delete_if { |sender, _| !@audience.include?(sender) }
      @answers.delete_if { |answer| !@audience.include?(answer[1]) }
    end

    def open_channel
      @match = Digest::SHA256.hexdigest(JSON.generate(['typing-observer', *@identity, @control_epoch]))[0, 24]
      @channel_factory.call(program: @program, match: @match, owner: @owner, viewer: @viewer,
        members: @members, clock: @clock, audience: -> { @player ? @audience : @players.map(&:downcase) })
    end

    def publish(now)
      listeners = @channel.listeners
      if @channel.epoch != @epoch
        @epoch = @channel.epoch
        # A returning player's new sender must advance past its retired
        # sequence so an existing listener can recover from the gap.
        @sequence = (now * 1_000_000).to_i
        @pending.clear
        @listeners = []
      end
      if @active && @player && @latest_prompt && !listeners.empty?
        if !@next_snapshot || now >= @next_snapshot || !(listeners - @listeners).empty?
          snapshot = []
          snapshot << @latest_prompt unless @pending.include?(@latest_prompt)
          snapshot << music_event(@soundtrack) if @soundtrack
          @pending.shift([@pending.length + snapshot.length - QUEUE_LIMIT, 0].max)
          @pending.concat(snapshot)
          @next_snapshot = now + RESYNC_INTERVAL
        end
      end
      @listeners = listeners
      return if listeners.empty? || (@next_send && now < @next_send)
      events = @player ? next_batch : [@help&.[](:question)].compact
      return if events.empty?
      data = GameRoomRealtime::Protocol.encode(match: @match, epoch: @epoch, sequence: @sequence,
        kind: 'event', body: {'round' => @round, 'feedback' => events})
      if @channel.send_event(data)
        @sequence += 1
        if @player
          remaining = events.length - @pending.shift(events.length).length
          @answers.shift(remaining)
        else
          @help.delete(:question)
        end
      end
      @next_send = now + INTERVAL
    end

    def next_batch
      size = 0
      (@pending + @answers).first(BATCH_SIZE).take_while do |event|
        size += JSON.generate(event).bytesize + 1
        size <= BATCH_BYTES
      end
    end

    def receive(sender, body)
      return unless @audience.include?(@viewer.downcase) &&
        GameRoomParticipants.includes?(@players, sender)
      events = body['feedback']
      return unless events.is_a?(Array) && events.length <= BATCH_SIZE
      selected = GameRoomParticipants.same?(sender, @perspective)
      events.each do |event|
        next unless event.is_a?(Array)
        kind, value, text = event
        case kind
        when 'prompt'
          next unless value.is_a?(Integer) && value > 0 && valid_text?(text)
          previous = @prompts[sender]
          next if previous && previous.first >= value
          @prompts[sender] = [value, text]
          @soundtracks.delete(sender)
          next unless selected && value > @last_prompt_id
          @last_prompt_id = value
          yield kind, text
        when 'finish'
          @prompts.delete(sender)
          @soundtracks.delete(sender)
          yield kind, nil if selected
        when 'music'
          rate, position = event[2], event[3]
          next unless @active && @prompts[sender]&.first == value && valid_music?(rate, position)
          next if @soundtracks[sender]&.first == value
          @soundtracks[sender] = [value, rate, position, @clock.call]
          next unless selected && value > @last_music_id
          @last_music_id = value
          yield kind, [rate, position]
        when 'error'
          yield kind, value if selected && value.is_a?(Integer) && value > 0
        when 'answer'
          reply = receive_answer(sender, event)
          yield 'help', reply if reply
        when *ECHO_KINDS
          yield kind, value if selected && valid_text?(value)
        end
      end
    end

    def receive_question(sender, body, now)
      return unless @active && @audience.include?(sender) &&
        now >= @question_after.fetch(sender, 0)
      events = body['feedback']
      return unless events.is_a?(Array) && events.one? && events.first.is_a?(Array)
      kind, target, id, command = events.first
      return unless kind == 'ask' && target.is_a?(String) && target.casecmp?(@viewer) &&
        id.is_a?(Integer) && id.between?(1, GameRoomRealtime::Protocol::MAX_SEQUENCE) && HELP_COMMANDS.include?(command)
      @question_after[sender] = now + HELP_INTERVAL
      yield [sender, id, command]
    end

    def receive_answer(sender, event)
      return unless @active && @help && GameRoomParticipants.same?(@help[:player], sender)
      _kind, recipient, id, index, final, part = event
      return unless recipient == @viewer.downcase && id == @help[:id] && valid_text?(part)
      parts = @help[:parts]
      return unless index.is_a?(Integer) && index == parts.length && index < HELP_PARTS
      parts << part
      return unless final == true
      @help = nil
      parts.join
    end

    def help_parts(value)
      # A pasted sentence can span the whole document. Bound the work on
      # the player's input thread before sanitising or splitting UTF-8.
      text = GameRoomContent.utf8(value.to_s.byteslice(0, HELP_TEXT_BYTES + 4)).scrub('').gsub(/[[:cntrl:]]/, ' ')
      parts = []
      while !text.empty? && parts.length < HELP_PARTS
        part = text.byteslice(0, TEXT_BYTES).scrub('')
        parts << part
        text = text.byteslice(part.bytesize..)
      end
      parts[-1] = parts[-1].byteslice(0, TEXT_BYTES - 3).scrub('') + '…' unless text.empty?
      parts
    end

    def music_event(soundtrack)
      id, rate, position, started_at = soundtrack
      ['music', id, rate, (position + (@clock.call - started_at) * rate).round(3)]
    end

    def valid_music?(rate, position)
      rate.is_a?(Numeric) && rate.between?(1, SurvivalRules::MAX_RATE) &&
        position.is_a?(Numeric) && position.between?(0, 30)
    end

    def bounded_text(value)
      text = GameRoomContent.utf8(value).gsub(/[[:cntrl:]]/, ' ')
      return text if text.bytesize <= TEXT_BYTES
      text.byteslice(-TEXT_BYTES, TEXT_BYTES).scrub('')
    end

    def valid_text?(text)
      text.is_a?(String) && text.valid_encoding? && text.bytesize.between?(1, TEXT_BYTES) && !text.match?(/[[:cntrl:]]/)
    end
  end
end
