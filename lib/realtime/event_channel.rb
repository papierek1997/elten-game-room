require_relative 'channel'

module GameRoomRealtime
  # Optional ordered lane for actions which cannot be replaced by a newer
  # position. Reliable RPC is finite background work, never a wait in a frame.
  class EventChannel < Channel
    LIMIT = 128
    EXPRESS_PREFIX = 'GR1:'.b.freeze
    EXPRESS_REPEAT = 0.032
    EXPRESS_HOLD = 0.5
    EXPRESS_LOOKAHEAD = 4
    attr_writer :required_members

    def initialize(event_work: nil, event_work_factory: nil, express_action: nil, **args)
      super(**args)
      @express_action = express_action
      @unconfirmed, @express_waiting, @express_repeats = {}, {}, {} if express_action
      @event_work = Operation.new(clock: @clock, work: event_work, factory: event_work_factory)
      @event_outbox, @event_inbox = [], []
      @deliveries = []
      @event_generation = 0
    end

    # Default remains owner-mediated for other consumers. A peer game must
    # select a different wire dialect and authenticate actors in its rules.
    def enable_events(mode = 'pong-local-1', routing: :owner, membership_sequences: false)
      raise ArgumentError, 'unknown event routing' unless [:owner, :peers].include?(routing)
      @event_protocol, @event_routing = mode, routing
      @membership_sequences = membership_sequences
    end

    def required_members_present?
      return false unless connected?
      targets = event_targets
      missing_required(required_names(targets), targets).empty?
    end

    def prepare_events
      @event_work.warm unless @closed || @reconnect_requested
    end

    def tick
      super
      dispatch_events
      service_express
    rescue StandardError => error
      record_error(error, stage: :event_tick)
      reconnect(reason: 'EventTickFailed')
    end

    # With an explicit addressee this is private even if their seat departs
    # while the worker is queued. Never turn a missing target into broadcast.
    def send_event(data, only: nil, express: false)
      raise @internal_error if @internal_error
      return false unless !@closed && !@reconnect_requested && @event_protocol && connected? && data.is_a?(String) && data.bytesize <= Protocol::MAX_BYTES
      targets = event_targets
      if only.nil?
        required = required_names(targets)
        return true if targets.empty? && required.empty?
      else
        return false unless only.is_a?(String) && !only.empty? && targets.any? { |p| p.user.to_s.casecmp?(only) }
        only = only.downcase.freeze
        required = [only].freeze
      end
      if @event_outbox.length >= LIMIT
        reconnect(reason: 'ReliableOutboxFull')
        return false
      end
      express = express && only.nil? && !@membership_sequences
      payload = data.dup.freeze
      @event_outbox << [@session, @event_generation, payload, required, @clock.call, only, express]
      # Starting a finite worker does not run its RPC on this UI thread. Do
      # not wait for another form tick; also collect a completed prior send
      # before reusing its worker, preserving deliveries and FIFO ordering.
      dispatch_events
      return false if @closed || @reconnect_requested
      if express && @express_action && @event_routing == :peers && !targets.empty? &&
          data.bytesize + EXPRESS_PREFIX.bytesize <= Protocol::MAX_BYTES && missing_required(required, targets).empty?
        start_express(payload, targets, required)
      end
      true
    rescue StandardError => error
      record_error(error, stage: :event_send)
      reconnect(reason: 'EventSendFailed')
      false
    end

    def take_events
      result, @event_inbox = @event_inbox, []
      result.map do |sender, packet, received_at|
        @metrics.observe(:receive_wait, @clock.call - received_at)
        [sender, packet]
      end
    end

    # Send the real, already accepted action immediately as a best-effort copy.
    # The ordered write, recipients, timeout and ACKs remain mandatory.
    def send_express_event(data)
      send_event(data, express: true)
    end

    def reconnect(reason: nil)
      return if @internal_error || @reconnect_requested || @closed
      invalidate_events
      @event_work.cancel
      super(reason: reason)
    end

    def close
      invalidate_events
      @event_work.close
      super
    end

    private

    def start_express(data, targets, required)
      send_express_copy(data, targets)
      return if required.empty? || @express_repeats.size >= LIMIT
      # Spectators still get the normal send, but need no retry of a real
      # player's low-latency input. Pin the original native recipient IDs.
      ids = targets.filter_map { |target| target.id.to_s if required.include?(target.user.to_s.downcase) }.freeze
      @express_repeats[data] ||= [@clock.call + EXPRESS_REPEAT, required, ids]
    end

    def send_express_copy(data, targets)
      @session.send_unreliable(EXPRESS_PREFIX + data, to: targets)
    rescue StandardError => error
      raise unless Errors.expected?(error) # The reliable copy is already queued.
    end

    def service_express
      return if !@express_action || @membership_sequences || @closed || @reconnect_requested
      now = @clock.call
      @express_waiting.delete_if { |_key, (_packet, at)| now - at >= EXPRESS_HOLD }
      return if @express_repeats.empty? || !connected?
      @express_repeats.delete_if do |data, (at, required, ids)|
        next false if now < at
        if now - at < EXPRESS_REPEAT * 3
          targets = event_targets.select { |target| ids.include?(target.id.to_s) }
          send_express_copy(data, targets) unless targets.empty? || !missing_required(required, targets).empty?
        end
        true
      end
    end

    def dispatch_events
      return if @closed || @reconnect_requested
      if (result = @event_work.take)
        value, error = result
        if value.is_a?(Array) && value[0] == @event_generation && value[1] == :recipients_missing && !@closed
          # A departed addressee needs a fresh recipient-owned baseline on
          # return. It must not hold up unrelated players' queues.
          if value[2][5].nil?
            @event_outbox.length >= LIMIT ? reconnect(reason: 'ReliableOutboxFull') : @event_outbox.unshift(value[2])
          end
        elsif value.is_a?(Array) && value[0] == @event_generation && value[1] && !@closed
          record_error(value[1], stage: :reliable)
          reconnect
        elsif error && !@closed
          record_error(error, stage: :reliable_worker)
          reconnect
        elsif value.is_a?(Array) && value[0] == @event_generation && !@closed
          @metrics.observe(:queue_wait, value[4])
          @metrics.observe(:send_rpc, value[5])
          if value[2].respond_to?(:results)
            @deliveries << [value[2], @clock.call, value[3], value[6]]
          elsif value[2] != :no_recipients
            reconnect(reason: 'MissingReliableDeliveryResult')
          end
        end
      end
      if @event_work.expired?
        @last_error = 'ReliableSendTimeout'
        trace('reliable_send_timeout')
        reconnect
      end
      check_event_deliveries
      start_next_event
    end

    def check_event_deliveries
      @deliveries.delete_if do |delivery, started_at, required_ids, data|
        by_id = delivery.results.to_h do |recipient, status|
          id = recipient.respond_to?(:id) ? recipient.id.to_s : recipient.to_s
          [id, status]
        end
        # A missing status is pending, not success for an empty subset.
        statuses = required_ids.map { |id| by_id.fetch(id, :pending) }
        failed = statuses.any? { |status| ![:pending, :delivered].include?(status) }
        expired = statuses.include?(:pending) && @clock.call - started_at >= Operation::TIMEOUT
        if failed || expired
          @last_error = failed ? 'ReliableDeliveryFailed' : 'ReliableDeliveryTimeout'
          trace('delivery_failed', error: @last_error)
          reconnect
          break
        end
        complete = !statuses.include?(:pending)
        @express_repeats&.delete(data) if complete && data
        complete
      end
    end

    def start_next_event
      return if @closed || @reconnect_requested || !connected? || @event_work.busy? || @event_outbox.empty?
      if @deliveries.length >= LIMIT
        reconnect(reason: 'ReliableDeliveryQueueFull')
        return
      end
      entry = @event_outbox.first
      session, generation, data, required, queued_at, only, express = entry
      unless session.equal?(@session) && generation == @event_generation
        @event_outbox.shift
        return
      end
      unless missing_required(required, event_targets).empty?
        if only
          @event_outbox.shift
        elsif @clock.call - queued_at >= Operation::TIMEOUT
          reconnect(reason: 'RequiredRecipientMissing')
        end
        return
      end
      started = @event_work.start(:reliable) do
        begin
          # A scheduled worker may not run until after close/recovery. Do not
          # begin an obsolete write; an RPC already in flight is never killed.
          next nil if @closed || @reconnect_requested || generation != @event_generation || !session.equal?(@session)
          # A person can leave the table while their native media connection
          # remains open. Resolve both memberships at the actual send.
          targets = event_targets(session)
          targets = targets.select { |target| target.user.to_s.casecmp?(only) } if only
          if missing_required(required, targets).empty?
            required_ids = targets.select { |target| required.include?(target.user.to_s.downcase) }.map { |target| target.id.to_s }
            at = @clock.call
            delivery = targets.empty? ? :no_recipients : session.send_reliable(data, to: targets)
            [generation, nil, delivery, required_ids, at - queued_at, @clock.call - at, (data if express && @express_action)]
          else
            [generation, :recipients_missing, entry]
          end
        rescue StandardError => error
          # Keep the generation even on failure: an old send must not tear
          # down a replacement channel which already works.
          [generation, error]
        end
      end
      @event_outbox.shift if started
    end

    def event_targets(session = @session)
      return [] unless session
      remote_members(session, owner_only: @event_routing != :peers && !host?)
    end

    def required_names(targets = nil)
      names = @required_members || (targets || event_targets).map(&:user)
      names.map { |name| name.to_s.downcase }.reject { |name| name.casecmp?(@viewer) }.uniq.freeze
    end

    def invitation_priority_names; required_names; end

    def missing_required(names, targets)
      names - targets.map { |target| target.user.to_s.downcase }
    end

    def reset_connection(now, **options)
      invalidate_events
      @event_work.cancel
      super
    end

    def invalidate_events
      @event_generation += 1
      @unconfirmed&.clear
      @express_waiting&.clear
      @express_repeats&.clear
      @event_outbox.clear
      @event_inbox.clear
      @deliveries.clear
    end

    def metadata
      data = super
      data['events'] = @event_protocol if @event_protocol
      data
    end

    def receive_message(session, kind, message)
      if @express_action && kind == :unreliable && message.data.is_a?(String) && message.data.start_with?(EXPRESS_PREFIX)
        return receive_express(session, message)
      end
      return super unless kind == :reliable
      return if @closed || @reconnect_requested || !@session.equal?(session) || !@event_protocol
      sender = message.sender.user.to_s
      return unless authorized?(sender) && (@event_routing == :peers || host? || sender.casecmp?(@owner))
      packet = Protocol.decode(message.data, match: @match, epoch: @epoch)
      return unless packet && packet['k'] == 'event'
      key = sender.downcase
      if @membership_sequences
        id=message.sender.id
        previous=@event_memberships[key]
        peers=session.participants.select { |p| p.user.to_s.casecmp?(sender) }
        return unless !id.nil? && peers.any? { |p| p.id==id }
        if !@event_memberships.key?(key) || previous != id
          # A returning account gets a different native participant ID even
          # when the relay session/epoch remains open. A delayed callback from
          # a departed membership must not reset the new connection's watermark.
          return if !previous.nil? && peers.any? { |p| p.id==previous }
          return if peers.size != 1
          return unless sequence_history_available?(@event_memberships,key)
          @event_memberships[key]=id
          @event_sequences.delete(key)
        end
      end
      return if packet['n'] <= @event_sequences.fetch(key, -1)
      if @event_sequences.key?(key) && packet['n'] != @event_sequences[key] + 1
        @last_error = 'ReliableSequenceGap'
        trace('reliable_sequence_gap')
        reconnect(reason: 'ReliableSequenceGap')
        return
      end
      early = @unconfirmed && @unconfirmed.delete(key)
      confirmed = early && early['n'] == packet['n']
      if confirmed && early != packet
        reconnect(reason: 'ConflictingEventCopies')
        return
      end
      if !confirmed && @event_inbox.length >= LIMIT
        reconnect(reason: 'ReliableInboxFull')
        return
      end
      return unless sequence_history_available?(@event_sequences, key)
      @event_sequences[key] = packet['n']
      now = @clock.call
      @event_inbox << [key, packet, now] unless confirmed
      promote_express(key, now)
      @last_packet_at = now
    end

    def receive_express(session, message)
      return if @membership_sequences
      return if @closed || @reconnect_requested || !@session.equal?(session) || !@event_protocol || @event_routing != :peers
      return if message.data.bytesize > Protocol::MAX_BYTES || @event_inbox.length >= LIMIT
      sender = message.sender.user.to_s
      return unless authorized?(sender)
      key = sender.downcase
      return if !@event_sequences.key?(key) &&
        @event_sequences.size + @unconfirmed.size + @express_waiting.size >= SEQUENCE_HISTORY_LIMIT
      packet = Protocol.decode(message.data.byteslice(EXPRESS_PREFIX.bytesize..), match: @match, epoch: @epoch)
      return unless packet && packet['k'] == 'event' && packet['d']['action'] == @express_action
      next_sequence = @event_sequences.fetch(key, 0) + 1
      now = @clock.call
      if packet['n'] == next_sequence
        admit_express(key, packet, now)
      elsif packet['n'].between?(next_sequence + 1, next_sequence + EXPRESS_LOOKAHEAD)
        # A hit can arrive before an earlier wall cue or Arcade effect.
        # Keep just the nearest future copy, without advancing the ordered lane.
        held = @express_waiting[key]
        if held ? packet['n'] < held[0]['n'] : @express_waiting.size < LIMIT
          @express_waiting[key] = [packet, now]
        end
      end
    end

    def promote_express(key, now)
      return if @membership_sequences
      held = @express_waiting&.[](key)
      return unless held
      packet, received_at = held
      following = @event_sequences.fetch(key) + 1
      return if packet['n'] > following && now - received_at < EXPRESS_HOLD
      @express_waiting.delete(key)
      admit_express(key, packet, received_at) if packet['n'] == following && now - received_at < EXPRESS_HOLD && authorized?(key)
    end

    def admit_express(key, packet, received_at)
      return if @unconfirmed.key?(key) || @unconfirmed.size >= LIMIT || @event_inbox.length >= LIMIT
      @unconfirmed[key] = packet
      @event_inbox << [key, packet, received_at]
    end

    def attach(session)
      super
      # A replacement invitation can bypass reset_connection. An unfinished
      # send and its timeout belong only to the session that queued it.
      @event_work.cancel
      invalidate_events
      @event_sequences = {}
      @event_memberships = {}
      return unless @event_protocol
      session.on_reliable do |message|
        next if @closed || !@session.equal?(session)
        guarded_callback(:reliable_message) { receive_message(session, :reliable, message) }
      end
    end
  end
end
