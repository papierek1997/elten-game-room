# frozen_string_literal: true

require 'digest'
require 'thread'
require_relative 'game_snapshot'
require_relative 'game_participants'

# One owned, authenticated prefix. A changed earlier record, actor, session or
# dependency invalidates it; returned reducers never share its mutable model.
class GameRoomReplayCache
  MAX_BYTES = 8 * 1024 * 1024
  Entry = Data.define(:key, :identities, :count, :signature, :checkpoint, :prepared)

  # For a private reducer that may resume a copied effect from an earlier
  # receipt. Reuse an exact, closed view only, not a prefix from a different
  # hand, account or visit. Replays always get their own writable model.
  class AccountView
    Entry = Data.define(:source, :repository, :visit, :language, :authority, :key, :capture)

    def initialize
      @lock = Mutex.new
    end

    def fetch(session, events, repository, language:)
      return yield unless events.is_a?(GameRoomSnapshot::EventLog) && events.owned? &&
        events.retained_bytes <= MAX_BYTES && !session['__private_viewer'].to_s.empty? &&
        session['table_id'] && repository.respond_to?(:replay_resource_identity) && repository.respond_to?(:replay_authentication_identity)
      visit = repository.replay_resource_identity(session)
      authority = repository.replay_authentication_identity if visit
      return yield unless authority
      bytes = context_bytes(session, repository.players_for(session))
      return yield unless bytes && bytes.bytesize + events.retained_bytes <= MAX_BYTES
      key = Digest::SHA256.digest(bytes)
      ticket = Object.new
      hit = @lock.synchronize do
        entry = @entry
        if entry && entry.source.equal?(events) && entry.repository.equal?(repository) && entry.visit.equal?(visit) &&
            entry.language.equal?(language) && entry.authority == authority && entry.key == key
          entry.capture
        else
          @ticket = ticket
          @entry = nil
        end
      end
      return hit.restore if hit

      result = yield
      capture = GameRoomSnapshot.capture(result)
      if events.retained_bytes + bytes.bytesize + capture.bytesize <= MAX_BYTES
        entry = Entry.new(events, repository, visit, language, authority, key, capture)
        @lock.synchronize { @entry = entry if @ticket.equal?(ticket) }
      end
      result
    end

    private

    def context_bytes(session, players)
      # The delivery counter is not a rule. Keep all semantic fields including
      # own draw values, table owner and participant identities.
      Marshal.dump([session.reject { |k, _| k == '__game_revision' }, players])
    rescue TypeError
      nil
    end
  end

  class Input
    class UnserializableContext < TypeError; end
    attr_reader :session, :players, :events, :records, :retained_bytes, :retention_bytes, :public_owner

    def initialize(session, events, repository, previous: nil, public_input: false)
      @session, @players = copy_context(session, repository.players_for(session))
      sealed = events.is_a?(GameRoomSnapshot::Log) && events.owned?
      @source = sealed ? events : nil
      @authentication = repository.replay_authentication_identity if sealed && repository.respond_to?(:replay_authentication_identity)
      @public_owner = repository if public_input && @authentication
      reusable = @authentication && previous && previous.instance_variable_get(:@authentication) == @authentication &&
        previous.instance_variable_get(:@context_key) == @context_key
      prior_source = previous.instance_variable_get(:@source) if reusable
      if prior_source && prior_source.equal?(events)
        %i[by_event sizes retained_bytes borrowed_bytes signatures records events retention_bytes].each do |name|
          instance_variable_set("@#{name}", previous.instance_variable_get("@#{name}"))
        end
        return
      end
      prefix = matching_prefix_length(prior_source, events)
      @by_event = prefix.positive? ? previous.instance_variable_get(:@by_event).dup : {}.compare_by_identity
      @sizes = prefix.positive? ? previous.instance_variable_get(:@sizes).dup : []
      @retained_bytes = prefix.positive? ? previous.retained_bytes : 0
      @borrowed_bytes = prefix.positive? ? previous.instance_variable_get(:@borrowed_bytes) : 0
      @signatures = prefix.positive? ? previous.instance_variable_get(:@signatures).dup : [Digest::SHA256.digest('authenticated-replay-prefix-v1').freeze]
      @records = prefix.positive? ? previous.instance_variable_get(:@records).dup : []
      source = events.is_a?(Array) ? events : events.to_a
      source.drop(prefix).each_with_index do |event, offset|
        index = prefix + offset
        prior = previous && previous.record_at(index)
        # Reuse only owned, sealed values. Recheck authentication even for an
        # unchanged raw event; its current controller interpretation may differ.
        row = if prior && prior.first.eql?(event)
          prior.first
        elsif sealed
          event
        else
          Marshal.load(Marshal.dump(event))
        end
        actor = repository.actor_of(row, @session)
        actor = actor.dup.freeze if actor.is_a?(String)
        record = [row, repository.event_id(row), actor]
        if prior && record.eql?(prior)
          record = prior
        else
          seal(record)
        end
        if record.equal?(prior) && @signatures.last == previous.signature(index)
          @signatures << previous.signature(index + 1)
          @sizes << previous.record_bytes(index)
        else
          encoded=Marshal.dump(record)
          @signatures << Digest::SHA256.digest(@signatures.last + encoded).freeze
          @sizes << encoded.bytesize
        end
        @retained_bytes += @sizes.last
        @borrowed_bytes += @sizes.last if sealed && row.equal?(event)
        @by_event[row] = [index, record].freeze
        @records << record
      end
      @events = if prefix.positive?
        (previous.events.dup.concat(@records.drop(prefix).map(&:first))).freeze
      else
        @records.map(&:first).freeze
      end
      @by_event.freeze
      @records.freeze
      @signatures.freeze
      @sizes.freeze
      # Borrowed rows already belong to the bounded native log. Account for
      # this cache's indexes/digests, not another imagined copy of those rows.
      @retention_bytes = @retained_bytes - @borrowed_bytes + @records.length * 192
    end

    def actor_of(event, _session = nil); @by_event.fetch(event).last[2]; end
    def event_id(event); @by_event.fetch(event).last[1]; end
    def index_of(event); @by_event.fetch(event).first; end

    # Reducers return one index per accepted input, in wire order. When
    # every input was accepted the owned native log is already the result.
    def accepted_rows(indices, mutable_raw: false)
      return @source if @source && indices.size == @source.size
      selected = indices.size == @events.size ? @events : indices.map { |i| @events.fetch(i) }
      # Some legacy reducers expose a writable result list for raw callers.
      # Never hand out our own array; its authenticated entries stay sealed.
      return selected.frozen? ? selected.dup : selected if mutable_raw && !@source
      GameRoomSnapshot::Log.from_sealed(selected, bytes: @retained_bytes)
    end

    # A reducer continuing an authenticated checkpoint needs a writable
    # list of its canonical records. Most checkpoints accepted every input;
    # copy that slice without resolving one stored index per old turn.
    def mutable_accepted_prefix(indices, count)
      return @events.take(count) if indices.size == count
      indices.map { |i| @events.fetch(i) }
    end

    def signature(count = @records.length)
      @signatures.fetch(count)
    end

    def record_at(index); @records[index]; end
    def record_bytes(index); @sizes.fetch(index); end

    def retain_public_input?(additional_bytes: 0)
      @public_owner && @retention_bytes + @context_bytes + @source.retained_bytes + additional_bytes <= MAX_BYTES
    end

    private
    def matching_prefix_length(prior, events)
      return 0 unless prior && prior.size <= events.size
      return prior.size if events.is_a?(GameRoomSnapshot::Log) && events.direct_append_of?(prior)
      prior.each_with_index.all? { |item, i| item.equal?(events[i]) } ? prior.size : 0
    end

    def copy_context(session, players)
      encoded = Marshal.dump([session, players])
      @context_bytes = encoded.bytesize
      # Some games expose their returned roster as a mutable view. Never
      # use that view to authenticate the next call's original seat context.
      @context_key = Digest::SHA256.digest(encoded).freeze
      Marshal.load(encoded)
    rescue TypeError => error
      raise UnserializableContext, error.message
    end

    def seal(value)
      case value
      when Hash then value.each { |key,item| seal(key); seal(item) }
      when Array, Struct then value.each { |item| seal(item) }
      end
      value.freeze
    end
  end

  def initialize
    @lock = Mutex.new
    @generation = 0
    @entry = nil
  end

  # Serialized owned checkpoint/log budget, not a process-memory measurement.
  # Consumers retaining additional prepared inputs can drop those too when
  # the bounded checkpoint was refused, without inspecting private Entry state.
  def retained_bytes
    @lock.synchronize { @entry ? @entry.checkpoint.bytesize : 0 }
  end

  # For public reducers whose game rules do not read the delivery revision.
  # A newer revision still rechecks the actual rows, actor authority, roster
  # and all semantic session fields. Mutable/offline adapters always re-read.
  def public_input(session, events, repository)
    unless events.is_a?(GameRoomSnapshot::Log) && events.owned? && repository.respond_to?(:replay_authentication_identity)
      return Input.new(session, events, repository)
    end
    candidate = @lock.synchronize { @entry&.prepared }
    previous = candidate if candidate && candidate.public_owner.equal?(repository)
    Input.new(session.reject { |key, _| key == '__game_revision' }, events, repository,
      previous: previous, public_input: true)
  end

  # Reducer checkpoints precede any presentation-only pending transitions.
  # A historical view may be read without evicting the longer current prefix.
  def reduce(input, context:, identities: [])
    key = Digest::SHA256.digest(Marshal.dump([input.session, input.players, context])).freeze
    entry, ticket = @lock.synchronize { [@entry, @generation += 1] }
    count = input.events.length
    prefix = 0
    checkpoint = nil
    same_context = entry && entry.key == key && entry.identities.length == identities.length &&
      entry.identities.zip(identities).all? { |left, right| left.equal?(right) }
    if same_context && entry.count <= count
      if input.signature(entry.count) == entry.signature
        prefix = entry.count
        checkpoint = entry.checkpoint.restore
        return checkpoint if prefix == count
      end
    end
    result = yield(checkpoint, prefix)
    signature = input.signature
    encoded = GameRoomSnapshot.capture(result)
    @lock.synchronize do
      if ticket == @generation
        historical = same_context && entry.equal?(@entry) && @entry.count > count
        unless historical
          prepared = input if input.retain_public_input?
          @entry = encoded.bytesize <= MAX_BYTES ? Entry.new(key, identities.dup.freeze, count, signature, encoded, prepared) : nil
        end
      end
    end
    result
  end
end
