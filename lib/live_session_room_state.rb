class GameRoomLiveSessionStore
  # Owned by the store mutex. A room is evicted as one generation, so no
  # parallel cache can survive its records or be reused by an old callback.
  class RoomState
    attr_accessor :records, :record_keys, :message_records, :pending_move,
      :recovered_moves, :stack_cursor, :received_sequences, :private_game_messages,
      :record_generation, :validated_records, :control_lock, :attachment, :ownership_token,
      :io_count, :subscription_count, :public_game_previews, :private_draws, :verified_pools, :shared_draws, :shared_draw_lock,
      :game_projection, :control_projection, :history_corrections, :content,
      :compacted_game_through, :compacted_game_id, :compacted_archive_id, :compaction_recheck
    attr_reader :clock_revisions, :resource_id, :departures
    attr_accessor :departure_retry_at

    def initialize
      @records, @recovered_moves, @private_game_messages = [], [], []
      @public_game_previews = []
      @private_draws, @verified_pools = {}, {}
      @shared_draws = {}
      @shared_draw_lock = Mutex.new
      @record_keys, @message_records, @received_sequences = {}, {}, {}
      @clock_revisions = Hash.new(0)
      @departures, @departure_retry_at = {}, 0
      @ownership_token = Object.new
      @stack_cursor = @record_generation = @io_count = @subscription_count = 0
      @history_corrections = 0
      @compacted_game_through = 0
    end

    def retained?
      @pending_move || @io_count.positive? || @subscription_count.positive? ||
        !@recovered_moves.empty? || !@private_game_messages.empty? || @control_lock&.locked?
    end

    # A fresh native membership may rejoin this resource, but a coincident
    # application table number does not authorize reusing another UUID's log.
    def bind_resource!(native_id)
      if @resource_id && @resource_id != native_id
        raise GameRoomLiveSessionStore::ResourceConflict, 'The table connection changed'
      end
      @resource_id ||= native_id.dup.freeze
    end

    def take_recovered_moves(session_id)
      taken = []
      @recovered_moves.delete_if do |record|
        canonical = @message_records[[record.sender.downcase, record.message_id]] || record
        next false unless canonical.packet.dig('data', 'session_id') == session_id
        @compaction_recheck = true if @compacted_game_through.positive? && compacted_game_record?(canonical)
        taken << canonical
      end
      taken
    end

    def take_private_game_messages(session_id)
      take_match_messages(@private_game_messages, session_id)
    end

    def take_public_game_previews(session_id)
      take_match_messages(@public_game_previews, session_id)
    end

    def note_departure(person)
      return unless person.respond_to?(:id) && person.respond_to?(:user) &&
        GameRoomEventProtocol.account_name?(person.user) && GameRoomEventProtocol.visit_id?(person.id)
      # A delayed callback from an earlier visit must not replace the queued
      # receipt for this account's newer, already-confirmed departure.
      visit = person.id.dup.freeze
      key = [person.user.downcase.freeze, visit].freeze
      @departures[key] ||= [visit, person.user.dup.freeze, SecureRandom.uuid].freeze
      # Each participant also witnesses handover; a non-owner does no I/O.
      # Keep at most one room history's worth, even for an indefinitely open room.
      @departures.shift while @departures.size > GameRoomLiveSessionStore::STACK_ENTRIES
    end

    # Preview and addressed messages belong to one visit. A lost connection,
    # unlike a confirmed exit, is not a decision to abandon an uncertain move.
    # The durable log and private receipts are never erased here.
    def finish_visit(keep_writes: false)
      @departures.clear
      @departure_retry_at = 0
      unless keep_writes
        @pending_move = nil
        @compaction_recheck = true if @compacted_game_through.positive? && !@recovered_moves.empty?
        @recovered_moves.clear
      end
      @private_game_messages.clear
      @public_game_previews.clear
    end

    # Only obsolete game payloads are retired. Room/chat/control metadata and
    # the current import remain available, including after a late callback.
    def compacted_game_record?(record)
      return false unless record.sequence <= @compacted_game_through
      data = record.packet['data']
      case record.packet['kind']
      when 'game_action' then data['session_id'] != @compacted_game_id
      when 'game_archive' then data['archive_id'] != @compacted_archive_id
      else false
      end
    end

    private

    def take_match_messages(queue, session_id)
      taken = []
      queue.delete_if { |entry| taken << entry if entry[:session_id] == session_id }
      taken
    end
  end

  private

  def room_state(table_id)
    @rooms[table_id] ||= RoomState.new
  end
end
