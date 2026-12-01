require_relative 'game_replay_cache'

# The presenter owns turn announcements, not the reducer. Keep one bounded
# projection for this match; never reuse an imported/mutable history by size.
class GameRoomTurnHistory
  Log = GameRoomSnapshot::HistoryLog
  EMPTY = Log.from_owned([])

  def initialize
    @entries, @changed = {}, {}
  end

  def record(entry)
    return unless entry
    id = entry.event_id.to_i
    # Actor and text can still belong to the live game. Own the entry before
    # it joins an immutable history shared between two presentation snapshots.
    @entries[id] = Log.append(EMPTY, [entry]).first
    @changed[id] = @entries[id] if @source
  end

  def render(history)
    return history if @entries.empty?
    source = history.equal?(@view) ? @source : history
    return @view if @source.equal?(source) && @changed.empty? && @view
    unless source.instance_of?(Log) && source.frozen? && source.ordered &&
        source.retained_bytes <= GameRoomReplayCache::MAX_BYTES
      forget_projection
      return merge_rows(source, @entries)
    end
    if append_only?(source)
      suffix = merge_rows(source.drop(@source.size), @changed)
      rendered = Log.append_owned(@view, suffix)
    else
      rendered = Log.from_owned(merge_rows(source, @entries))
    end
    forget_projection
    @source, @view = source, rendered if source.retained_bytes + rendered.retained_bytes <= GameRoomReplayCache::MAX_BYTES
    rendered
  end

  private

  def forget_projection
    @source = @view = nil
    @changed.clear
  end

  def append_only?(source)
    return false unless @source && @source.size <= source.size
    boundary = @view.last&.event_id.to_i
    first = source[@source.size]
    return false if (first && first.event_id.to_i <= boundary) || @changed.any? { |id, _| id <= boundary }
    @source.equal?(source) || source.direct_append_of?(@source) ||
      @source.each_with_index.all? { |entry, i| entry.equal?(source[i]) }
  end

  def merge_rows(history, turns)
    rows = history.reject { |entry| entry.kind == :turn }
    pending = turns.keys.sort
    index = 0
    merged = []
    rows.each_with_index do |entry, i|
      id = entry.event_id.to_i
      while index < pending.size && pending[index] < id
        merged << turns.fetch(pending[index])
        index += 1
      end
      merged << entry
      if pending[index] == id && rows[i + 1]&.event_id&.to_i != id
        merged << turns.fetch(id)
        index += 1
      end
    end
    pending.drop(index).each { |id| merged << turns.fetch(id) }
    merged
  end
end
