require_relative '../../support/bridge'
require_relative '../../../lib/game_repository'
include GameRoomTest::Assertions

class CountedBridge < GameRoomGames::Bridge
  attr_accessor :applied
  private def apply_replay_event(...)
    self.applied = applied.to_i + 1
    super
  end
end

table = GameRoomTest::BridgeTable.new
table.calls('1H', 'P', 'P', 'P')
44.times { assert_equal(:ok, table.play_lowest_legal) }
rows = table.events.map { |r| r.merge('__insertion_user' => r.fetch('actor')) }
session = table.session.merge('__players' => table.replay.players, 'table_id' => 81, 'id' => 7)
repo = GameRepository.new(nil, transport: Object.new)
game = CountedBridge.new
prefix = GameRoomSnapshot::EventLog.from_owned(rows.take(rows.size - 1))
log = GameRoomSnapshot::EventLog.from_owned(rows, previous: prefix)
before = game.replay(session, prefix, repo)
original = before.accepted_events
game.applied = 0
full = game.replay(session, log, repo)
assert_equal(1, game.applied, 'One additional bridge card replayed earlier tricks')
game.applied = 0
assert_equal(full, game.replay(session, log, repo))
assert_equal(0, game.applied)
assert_equal(rows.length - 1, original.size)
GameRoomParticipantDecisionEvents.attach(before, original)
increment = game.incremental_replay(before, session, [log.last], repo)
assert_equal(full, increment, 'UI-owned single event does not match the confirmed whole projection')
assert_equal(full.accepted_events, GameRoomParticipantDecisionEvents.for(increment))
assert_equal(rows.length - 1, original.size, 'The previous accepted prefix changed')

# Bound the actual history lookup, not elapsed time or the total number of entries.
reads = 0
GameRoomGames::HistoryEntry.prepend(Module.new do
  define_method(:event_id) { reads += 1; super() }
end)
texts = game.describe_event_for_display(log.last, repo, increment, 'Spectator')
assert(texts.size == 2 && texts.last.include?('wins the trick'), 'Last play or trick win missing')
assert(reads <= 8, "Two lines inspected #{reads} previous history entries")
puts 'PASS Bridge confirmed suffix, protected source, decision-author alias and indexed trick narration'
