# frozen_string_literal: true
require_relative 'game_replay_cache'
require_relative 'game_room_localization'

# A one-to-one history projection (e.g. coordinates from either end of a
# board). Callers own the meaning of each fixed slot. Mutable histories must
# always be rendered from scratch; the cache only holds sealed snapshots.
class GameRoomHistoryViewCache
  def initialize(slots:)
    @views = Array.new(slots)
    @budget = GameRoomReplayCache::MAX_BYTES / slots
  end

  def project(source, slot, &render)
    return source.map(&render) unless source.instance_of?(GameRoomSnapshot::HistoryLog) && source.owned?
    previous, shown, old_locale = @views.fetch(slot)
    locale = GameRoomLocalization.cache_token
    if source.retained_bytes > @budget
      @views[slot] = nil
      return source.map(&render)
    end
    if previous && old_locale.equal?(locale)
      return shown if previous.equal?(source)
      prefix = source.direct_append_of?(previous) || (previous.size <= source.size &&
        previous.each_with_index.all? { |entry, i| entry.equal?(source[i]) })
    end
    result = if prefix
      GameRoomSnapshot::HistoryLog.append_owned(shown, source.drop(previous.size).map(&render))
    else
      GameRoomSnapshot::HistoryLog.from_owned(source.map(&render))
    end
    @views[slot] = [source, result, locale].freeze if source.retained_bytes + result.retained_bytes <= @budget
    result
  end
end
