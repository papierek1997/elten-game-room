module GameRoomStatistics
  class QueueError < StandardError; end
  class QueueFull < QueueError; end
  class InvalidQueueData < QueueError; end
  class InvalidQueueState < QueueError; end
  class ConflictingPayload < InvalidQueueData
    attr_reader :key
    def initialize(message, key: nil)
      super(message)
      @key = key
    end
  end

  class Queue
    PATH = "statistics-pending.json".freeze
    MAX_PENDING = 4096
    MAX_ACKNOWLEDGED = 2048

    def initialize(storage:, user:, before_write: nil, path: PATH, on_already_acknowledged: nil)
      @storage, @user = storage, copy_user(user).freeze
      @before_write = before_write
      @on_already_acknowledged = on_already_acknowledged
      @path = path
    end

    def push(key, payload)
      push_many([[key, payload]])
    end

    # Match identity has one original date even after restoring a saved game.
    # Do not weaken comparisons for a different game, mode or match identity.
    def self.equivalent?(first, second)
      return true if first.eql?(second)
      return false unless first.is_a?(Hash) && second.is_a?(Hash)
      if first['kind'] == 'darts_result' && first['result_key'].is_a?(String) &&
          first['result_key'].match?(/\A[0-9a-f]{64}\z/) && first['match'] == first['result_key'] &&
          [true, false].include?(first['publish']) && [true, false].include?(second['publish'])
        # A later opt-in or opt-out applies to future finishes. Retain the
        # first result's publication choice; all sporting data must match.
        return first.except('publish').eql?(second.except('publish'))
      end
      if first['kind'] == 'sports_result' &&
          first['match_key'].is_a?(String) && !first['match_key'].empty?
        # A local append acknowledgement can precede the canonical server time
        # by a second. Preserve the first date, never relax the actual outcome.
        return first.reject { |field, _| %w[finished_at day_key].include?(field) }.eql?(
          second.reject { |field, _| %w[finished_at day_key].include?(field) })
      end
      return false unless %w[started completed].include?(first["kind"]) && first["match"].is_a?(String)
      first.reject { |field, _| field == "day_key" }.eql?(second.reject { |field, _| field == "day_key" })
    end

    def push_many(entries)
      entries = entries.map { |key, payload| [copy_key(key), copy_payload(payload)] }
      added = false
      acknowledged = [] if @on_already_acknowledged
      update_state do |state|
        account = state["accounts"][@user] ||= {"pending" => {}, "acknowledged" => {}}
        entries.each do |key, payload|
          previous = account["pending"][key] || account["acknowledged"][key]
          if previous
            unless self.class.equivalent?(previous, payload)
              raise ConflictingPayload.new("Statistics queue key has a different payload", key: key)
            end
            acknowledged << previous if acknowledged && account["acknowledged"].key?(key)
          else
            raise QueueFull, "Statistics pending queue is full" if account["pending"].size >= MAX_PENDING
            account["pending"][key] = payload
            added = true
          end
        end
      end
      acknowledged&.each { |payload| @on_already_acknowledged.call(payload) }
      added
    end

    def acknowledge(entries)
      raise InvalidQueueData, "Statistics acknowledgement must be an array" unless entries.instance_of?(Array)
      entries = entries.map do |entry|
        unless entry.instance_of?(Array) && entry.size == 2
          raise InvalidQueueData, "Statistics acknowledgement entries must be key/payload pairs"
        end
        [copy_key(entry[0]), copy_payload(entry[1])]
      end
      removed = 0
      pending = 0
      update_state do |state|
        account = state["accounts"][@user]
        next unless account
        entries.each do |key, payload|
          next unless account["pending"][key].eql?(payload)
          account["pending"].delete(key)
          account["acknowledged"][key] = payload
          account["acknowledged"].shift while account["acknowledged"].size > MAX_ACKNOWLEDGED
          removed += 1
        end
        pending = account["pending"].length
      end
      # The count belongs to the confirmed atomic write, not another full read.
      yield pending if block_given?
      removed
    end

    def batch(limit: 50)
      unless limit.instance_of?(Integer) && limit.between?(0, MAX_PENDING)
        raise InvalidQueueData, "Statistics batch limit must be an integer from 0 to 4096"
      end
      state = @storage.read_json(@path, default: {"version" => 1, "accounts" => {}})
      validate_state(state)
      account = state["accounts"][@user]
      return [] unless account
      account["pending"].first(limit).map { |key, payload| [copy_key(key), copy_payload(payload)] }
    end

    def pending?
      !batch(limit: 1).empty?
    end

    def size
      batch(limit: MAX_PENDING).size
    end

    private

    def update_state
      result = @storage.update_json(@path, default: {"version" => 1, "accounts" => {}}) do |state|
        @before_write&.call
        validate_state(state)
        yield state
        @before_write&.call
      end
      raise IOError, "Statistics queue storage did not confirm the write" unless result.instance_of?(Hash)
    end

    def exact_fields?(value, fields)
      value.instance_of?(Hash) && value.size == fields.size && fields.all? { |field| value.key?(field) }
    end

    def validate_state(state)
      unless exact_fields?(state, %w[version accounts]) && state["version"].eql?(1) && state["accounts"].instance_of?(Hash)
        raise InvalidQueueState, "Invalid statistics queue root"
      end
      state["accounts"].each do |user, account|
        copy_user(user)
        unless exact_fields?(account, %w[pending acknowledged])
          raise InvalidQueueState, "Invalid statistics queue account"
        end
        {"pending" => MAX_PENDING, "acknowledged" => MAX_ACKNOWLEDGED}.each do |field, limit|
          rows = account[field]
          unless rows.instance_of?(Hash) && rows.size <= limit
            raise InvalidQueueState, "Invalid statistics queue entries or capacity"
          end
          rows.each { |key, payload| copy_key(key); copy_payload(payload) }
        end
        if account["pending"].any? { |key, _payload| account["acknowledged"].key?(key) }
          raise InvalidQueueState, "Statistics entry is both pending and acknowledged"
        end
      end
      state
    rescue InvalidQueueData
      raise InvalidQueueState, "Statistics queue contains invalid stored data"
    end

    def copy_string(value)
      raise InvalidQueueData, "Statistics queue strings must be plain strings" unless value.instance_of?(String)
      raise InvalidQueueData, "Statistics queue string has invalid encoding" unless value.valid_encoding?
      String.new(value).encode(Encoding::UTF_8)
    rescue EncodingError
      raise InvalidQueueData, "Statistics queue string has invalid encoding"
    end

    def copy_user(user)
      user = copy_string(user)
      raise InvalidQueueData, "Statistics queue requires a signed-in account" if user.strip.empty?
      user
    end

    def copy_key(key)
      key = copy_string(key)
      raise InvalidQueueData, "Statistics queue key must contain 1 to 160 characters" unless key.length.between?(1, 160)
      key
    end

    def copy_payload(payload)
      raise InvalidQueueData, "Statistics queue payload must be a plain object" unless payload.instance_of?(Hash)
      payload.each_with_object({}) do |(key, value), result|
        field = copy_string(key)
        if value.instance_of?(String)
          value = copy_string(value)
        elsif ![Integer, Float, TrueClass, FalseClass, NilClass].any? { |type| value.instance_of?(type) } ||
            (value.instance_of?(Float) && !value.finite?)
          raise InvalidQueueData, "Statistics queue payload values must be finite JSON scalars"
        end
        result[field] = value
      end
    end
  end
end
