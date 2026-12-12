# An owned snapshot preserves Ruby value types, internal aliases and cycles,
# while sharing no mutable model with its producer. Copy failure is explicit;
# callers that can rebuild a projection own that narrowly scoped fallback.
module GameRoomSnapshot
  # A closed, owned log can be shared between worker/UI copies: neither the
  # collection nor any of its entries can change. Mutable game state still
  # uses Marshal, retaining its aliases, cycles and custom serialization.
  CONTEXT_KEY = :game_room_snapshot_capture_context

  class Log < Array
    attr_reader :retained_bytes

    def owned?; frozen? && @owned == true; end

    def self.from_owned(values, previous: nil, bytes: nil)
      return values if values.is_a?(self) && values.owned?
      prefix = previous.is_a?(self) && previous.owned? && previous.length <= values.length &&
        previous.each_with_index.all? { |item, index| item.equal?(values[index]) }
      tail = prefix ? values.drop(previous.length) : values.to_a
      return previous if prefix && tail.empty? && (bytes.nil? || bytes == previous.retained_bytes)
      pack_owned(values, prefix ? previous : nil, tail, bytes)
    end

    # The prefix cannot have been edited, because we build the concatenation
    # here. The caller transfers ownership of the new entries, not of inputs
    # which the UI or another author might still edit.
    def self.append_owned(previous, tail)
      raise ArgumentError, 'Expected an owned prefix of the same log type' unless previous.instance_of?(self) && previous.owned?
      return previous if tail.empty?
      pack_owned(previous + tail, previous, tail, nil)
    end

    def self.pack_owned(values, previous, tail, bytes)
      seen = {}.compare_by_identity
      tail.each { |item| seal(item, seen) }
      size = bytes || ((previous ? previous.retained_bytes : 0) + Marshal.dump(tail).bytesize + tail.length * 8)
      build_owned(values, size, previous, tail)
    end
    private_class_method :pack_owned

    def self.appending(previous = nil); AppendBuffer.new(self, previous); end

    # Public reducers can append and read the complete history so the ordinal
    # of a message does not reset when a checkpoint is reused. Older published
    # entries are never writable through this buffer.
    class AppendBuffer
      include Enumerable
      def initialize(family, previous)
        @family, @previous, @tail = family, previous, []
      end
      def <<(item); @tail << item; self; end
      def concat(items); @tail.concat(items); self; end
      def size; (@previous ? @previous.size : 0) + @tail.size; end
      alias length size
      def empty?; size.zero?; end
      def last; @tail.empty? ? @previous&.last : @tail.last; end
      def each(&block)
        return enum_for(:each) unless block
        @previous&.each(&block)
        @tail.each(&block)
        self
      end
      def finish; @previous ? @family.append_owned(@previous, @tail) : @family.from_owned(@tail); end
    end

    def self.build_owned(values, size, previous, _tail); new(values, size, previous: previous); end
    private_class_method :build_owned

    # The authenticated replay input has already recursively sealed each row.
    # Do not traverse all of those old record graphs on every refresh again.
    def self.from_sealed(values, bytes:)
      raise TypeError, 'Unsealed immutable log entry' unless values.all?(&:frozen?)
      new(values, bytes)
    end

    def self.seal(value, seen)
      return if seen[value]
      seen[value] = true
      case value
      when Hash
        value.each { |key, item| seal(key, seen); seal(item, seen) }
      when Array, Struct
        value.each { |item| seal(item, seen) }
      when String, Numeric, Symbol, NilClass, TrueClass, FalseClass
      else
        raise TypeError, "Unsupported immutable log value: #{value.class}"
      end
      value.freeze
    end
    private_class_method :seal

    def initialize(values, bytes, previous: nil)
      super(values)
      @retained_bytes, @owned = bytes, true
      # A child recognizes its immediate parent without retaining old arrays.
      @lineage = Object.new.freeze
      @parent_lineage = previous&.lineage
      freeze
    end
    private_class_method :new

    def initialize_copy(original)
      super
      @owned = false
      @lineage = @parent_lineage = nil
    end

    attr_reader :lineage
    protected :lineage

    def direct_append_of?(previous)
      owned? && previous.instance_of?(self.class) && previous.owned? && @parent_lineage.equal?(previous.lineage)
    end

    def _dump(_depth)
      context = Thread.current[CONTEXT_KEY]
      if owned? && context && context[:writing]
        index = context[:indexes][self]
        unless index
          index = context[:logs].length
          context[:indexes][self] = index
          context[:logs] << self
        end
        "R#{index}"
      else
        # Ordinary Marshal remains self-contained (archives, test snapshots,
        # debug output). Only capture's paired dump/load uses local references.
        'V' + Marshal.dump(Array.new(self))
      end
    end

    def self._load(payload)
      if payload.start_with?('R')
        context = Thread.current[CONTEXT_KEY]
        raise TypeError, 'Immutable log reference outside its snapshot' unless context && !context[:writing]
        item = context[:logs].fetch(Integer(payload.delete_prefix('R'), 10))
        raise TypeError, 'Invalid immutable log reference' unless item.is_a?(self) && item.owned?
        item
      elsif payload.start_with?('V')
        values = Marshal.load(payload.delete_prefix('V'))
        raise TypeError, 'Invalid immutable log contents' unless values.is_a?(Array)
        from_owned(values, bytes: payload.bytesize + values.length * 8)
      else
        raise TypeError, 'Invalid immutable log encoding'
      end
    end
  end

  # Native projected game rows have strictly increasing integer IDs, but
  # imported and test logs need not. Certify the order once on the owned
  # rows (and only the new suffix for an append). Never infer it from size.
  class EventLog < Log
    attr_reader :indexed, :next_sequence

    def self.build_owned(values, size, previous, tail)
      last_id = previous&.last_id || 0
      following = previous&.next_sequence
      ordered = (!previous || previous.indexed) && tail.all? do |row|
        id = row.is_a?(Hash) && (row['__id'] || row['id'])
        next false unless id.is_a?(Integer) && id > last_id
        last_id = id
        seq = row['sequence'].to_i + 1
        following = seq if !following || following < seq
        true
      end
      new(values, size, ordered, last_id, following, previous)
    end
    private_class_method :build_owned

    def initialize(values, size, indexed = false, last_id = 0, following = nil, previous = nil)
      @indexed, @last_id, @next_sequence = indexed, last_id, following
      super(values, size, previous: previous)
    end
    private_class_method :new

    def initialize_copy(source)
      super
      @indexed, @last_id, @next_sequence = false, 0, nil
    end

    attr_reader :last_id

    # A reducer may have rejected some wire rows. Share only entries from
    # this owned snapshot, in their original order (one linear pass).
    def sealed_selection(rows)
      return if !owned? || rows.size > size
      selected = 0
      each do |entry|
        break if selected == rows.size
        selected += 1 if entry.equal?(rows[selected])
      end
      return unless selected == rows.size
      return self if selected == size
      Log.from_sealed(rows, bytes: retained_bytes)
    end

    def row_for(id)
      return unless indexed && frozen? && id.is_a?(Integer) && id.positive? && id <= last_id
      return last if id == last_id
      row = bsearch { |entry| (entry['__id'] || entry['id']) >= id }
      row if row && (row['__id'] || row['id']) == id
    end

    def rows_after(id)
      return if !indexed || !frozen?
      return [] if empty? || last_id <= id
      first = bsearch_index { |entry| (entry['__id'] || entry['id']) > id }
      self[first..]
    end
  end

  # For histories, not wire rows. Binary search only on a sequence whose
  # ordering was verified when its owned entries were frozen. A new snapshot
  # verifies only the suffix after an unchanged, already-certified prefix.
  class HistoryLog < Log
    attr_reader :ordered

    # Before a seat changed, narration belongs to its original occupant.
    # All parts here are owned histories: copying their speech strings again
    # would make every read of a long match cost as much as its entire past.
    def self.with_seat_history(parts, current, after:)
      unless parts.all? { |part| part.instance_of?(self) && part.owned? } && current.instance_of?(self) && current.owned?
        raise ArgumentError, 'Seat history must use owned history logs'
      end
      tail = if current.ordered
        index = current.bsearch_index { |entry| entry.event_id.to_i > after }
        index ? current[index..] : []
      else
        current.select { |entry| entry.event_id.to_i > after }
      end
      return parts.first if parts.one? && tail.empty?
      entries = parts.flatten(1).concat(tail)
      # Use the known upper bound even when a portion of current isn't kept.
      build_owned(entries, parts.sum(&:retained_bytes) + current.retained_bytes, nil, entries)
    end

    # Construct the prefix ourselves; never certify an arbitrary replacement
    # array on the strength of the caller saying it is an append. Own the
    # new entries before sealing: UI-supplied actor/text strings stay mutable.
    def self.append(previous, entries)
      unless previous.is_a?(self) && previous.owned?
        previous = from_owned(GameRoomSnapshot.copy(previous.to_a))
      end
      return previous if entries.empty?

      encoded = Marshal.dump(entries)
      tail = Marshal.load(encoded)
      pack_owned(previous + tail, previous, tail, previous.retained_bytes + encoded.bytesize + 8 * tail.size)
    end

    def self.build_owned(values, size, previous, tail)
      last = previous.last.event_id.to_i if previous && !previous.empty?
      ordered = (!previous || previous.ordered) && tail.all? do |entry|
        id = entry.event_id.to_i
        valid = !last || id >= last
        last = id
        valid
      end
      new(values, size, ordered, previous)
    end
    private_class_method :build_owned

    def initialize(values, size, ordered = false, previous = nil)
      @ordered = ordered
      super(values, size, previous: previous)
    end

    def initialize_copy(source)
      super
      @ordered = false
    end

    def for_event(id)
      return select { |entry| entry.event_id.to_i == id } unless frozen? && ordered
      return [] if empty? || last.event_id.to_i < id
      if last.event_id.to_i == id
        first = size - 1
        first -= 1 while first.positive? && self[first - 1].event_id.to_i == id
        return self[first..]
      end
      first = bsearch_index { |entry| entry.event_id.to_i >= id }
      finish = first
      finish += 1 while finish < size && self[finish].event_id.to_i == id
      self[first...finish]
    end
  end

  def self.history_for_event(history, id)
    id = id.to_i
    return history.for_event(id) if history.is_a?(HistoryLog)
    history.to_a.select { |entry| entry.event_id.to_i == id }
  end

  # Usually the newly applied move is the last one. Any older/corrected
  # candidate must still match the whole stored row, not just its number.
  def self.includes_event?(events, event)
    return false if !events || events.empty?
    return true if events.last == event
    if events.is_a?(EventLog) && events.frozen? && events.indexed && event.is_a?(Hash)
      return events.row_for(event['__id'] || event['id']) == event
    end
    events.include?(event)
  end

  class Capture
    attr_reader :bytesize

    def initialize(value)
      context = {writing: true, indexes: {}.compare_by_identity, logs: []}
      @encoded = GameRoomSnapshot.with_context(context) { Marshal.dump(value).freeze }
      @logs = context[:logs].freeze
      @bytesize = @encoded.bytesize + @logs.sum(&:retained_bytes)
      freeze
    end

    def restore
      GameRoomSnapshot.with_context(writing: false, logs: @logs) { Marshal.load(@encoded) }
    end
  end

  def self.with_context(context)
    previous = Thread.current[CONTEXT_KEY]
    Thread.current[CONTEXT_KEY] = context
    yield
  ensure
    Thread.current[CONTEXT_KEY] = previous
  end

  def self.capture(value)
    Capture.new(value)
  end

  def self.copy(value)
    capture(value).restore
  end
end
