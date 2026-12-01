# frozen_string_literal: true
module GameRoomMahjong
  # Native rows normally arrive in increasing order. Unordered inputs keep
  # exactly the same duplicate rules; only they need an index of the prefix.
  class AcceptedRows
    def initialize(state, rows, repository)
      @rows, @repository = rows, repository
      @max = state.fetch(:mahjong_max_event_id) { rows.reduce(0) { |n,row| [n,repository.event_id(row).to_i].max } }
    end

    def seen?(id)
      return false if id > @max
      @known ||= @rows.to_h { |row| [@repository.event_id(row).to_i, true] }
      @known.key?(id)
    end

    def append(row, id)
      @rows << row
      @known[id] = true if @known
      @max = id if id > @max
      @max
    end

    def self.newly_accepted?(event, before, after)
      return false if before.equal?(after)
      old_max = before.state[:mahjong_max_event_id]
      last_id = after.state[:mahjong_last_event_id]
      if old_max && last_id && after.accepted_events.last == event && last_id > old_max
        return true
      end
      after.accepted_events.include?(event) && !before.accepted_events.include?(event)
    end

    # Caller supplies positions only for an authenticated checkpoint and an
    # append-only tape. A fresh hand starts a fresh private audit tape.
    def self.positions(input, rows, prefix = nil)
      count = prefix ? prefix.size : 0
      tail = rows.drop(count).map { |row| input.index_of(row) }
      if prefix.instance_of?(GameRoomSnapshot::Log) && prefix.owned?
        GameRoomSnapshot::Log.append_owned(prefix, tail)
      else
        GameRoomSnapshot::Log.from_owned(Array(prefix) + tail)
      end
    end
  end
end
