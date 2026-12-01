require_relative '../../games/base'
require_relative '../../lib/game_snapshot'
require_relative '../support/assertions'
include GameRoomTest::Assertions

class CountedEventHistory < GameRoomGames::HistoryEntry
  class << self; attr_accessor :reads; end
  def event_id
    self.class.reads = self.class.reads.to_i + 1
    super
  end
end
rows = (1..1200).flat_map { |id| Array.new(2) { |i| CountedEventHistory.new(text:"#{id}:#{i}",event_id:id) } }
ordered = GameRoomSnapshot::HistoryLog.from_owned(rows)
CountedEventHistory.reads = 0
assert_equal(%w[1199:0 1199:1],GameRoomSnapshot.history_for_event(ordered,1199).map(&:text))
assert_equal([],GameRoomSnapshot.history_for_event(ordered,1201))
assert(CountedEventHistory.reads < 35,'One event was looked up by walking the whole ordered log')
new_line = CountedEventHistory.new(text:'added',event_id:1201)
CountedEventHistory.reads = 0
appended = GameRoomSnapshot::HistoryLog.from_owned(ordered + [new_line], previous:ordered)
assert(CountedEventHistory.reads <= 3,'An authenticated immutable prefix was needlessly sorted or checked again')
assert_equal([new_line],GameRoomSnapshot.history_for_event(appended,1201))
corrected = CountedEventHistory.new(text:'later correction',event_id:1)
unsorted = GameRoomSnapshot::HistoryLog.from_owned(appended + [corrected], previous:appended)
assert_equal(['1:0','1:1','later correction'],GameRoomSnapshot.history_for_event(unsorted,1).map(&:text))
assert_equal(rows.last(2),GameRoomSnapshot.history_for_event(Marshal.load(Marshal.dump(ordered)),1200))
mutable = ordered.dup
mutable << corrected
assert_equal(['1:0','1:1','later correction'],GameRoomSnapshot.history_for_event(mutable,1).map(&:text))
actor = +'Alice'
line = CountedEventHistory.new(text:+'new', actor:actor, event_id:1201)
appended = GameRoomSnapshot::HistoryLog.append(ordered,[line])
assert_equal('Alice',appended.last.actor)
assert(!line.frozen? && !actor.frozen?,'Sealing a history mutated the sender')
actor << '!'; line.text << '!'
assert_equal(['Alice','new'],[appended.last.actor,appended.last.text])
assert(appended.ordered && appended.first.equal?(ordered.first),'Append did not retain the old closed prefix')
assert(GameRoomSnapshot::HistoryLog.append(appended,[]).equal?(appended),'An unchanged snapshot rebuilt its history')
assert_equal(['1:0','1:1','later correction'],
  GameRoomSnapshot::HistoryLog.append(appended,[corrected]).for_event(1).map(&:text))
puts 'PASS immutable history lookup, equal IDs, unordered corrections, suffix-only certification, roundtrip, mutable copy'
