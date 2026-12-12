require_relative '../../games/base'
require_relative '../../lib/game_snapshot'
require_relative '../../games/categories'
require_relative '../../games/cash_auction'
require_relative '../../games/mancala'
require_relative '../../games/uno'
require_relative '../../games/blackjack'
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
rewards = [[:chests_opening,'opening','Open'],[:reward,'ruby','Ruby'],[:result,'3:tie','Result']].map do |kind,key,text|
  CountedEventHistory.new(text:text,event_id:1201,kind:kind,key:key)
end
log = GameRoomSnapshot::HistoryLog.append(ordered,rewards)
projection = Struct.new(:history).new(log)
repository = Object.new
calls = 0
repository.define_singleton_method(:event_id) { |row| calls += 1; row.fetch('id') }
repository.define_singleton_method(:actor_of) { |_row| 'Bob' }
CountedEventHistory.reads = 0
event = {'id'=>1201,'action'=>'open_chests'}
stages = GameRoomGames::CashAuction.new.event_presentation_stages(event,repository,nil,projection,'Alice')
assert_equal([['Open'],[],['Ruby'],['Result']],stages.map { |stage| stage[:descriptions] })
assert_equal([1.0,nil,4.0,nil],stages.map { |stage| stage[:delay] })
assert_equal(1,calls,'Looking up an event ID once must suffice even with a long history')
assert(CountedEventHistory.reads < 35,'Opening boxes walked unrelated earlier history')
CountedEventHistory.reads = 0
categories = GameRoomGames::Categories.new
assert_equal(['Open','Ruby'],categories.describe_event({'id'=>1201,'action'=>'end_round'},repository,projection,'Alice'))
assert_equal([],categories.describe_event({'id'=>1202,'action'=>'answer_nonce'},repository,projection,'Alice'))
assert(CountedEventHistory.reads < 35,'A private submission or spoken round result walked the entire history')
deal = [[:deal, nil, 'Deal'], [:dealt_hand, 'Alice', 'Mine'], [:dealt_hand, 'Bob', 'Hidden']].map do |kind, actor, text|
  CountedEventHistory.new(text: text, event_id: 1201, kind: kind, actor: actor)
end
table = Struct.new(:history, :state).new(GameRoomSnapshot::HistoryLog.append(ordered, deal), {players: %w[Alice Bob]})
costs = {}
[[GameRoomGames::Mancala, 'sow'], [GameRoomGames::Uno, 'play'], [GameRoomGames::Blackjack, 'deal']].each do |game, action|
  CountedEventHistory.reads = 0
  id = action == 'deal' ? 1201 : 1199
  expected = action == 'deal' ? %w[Deal Mine] : %w[1199:0 1199:1]
  assert_equal(expected, game.new.describe_event({'id'=>id, 'action'=>action}, repository, table, 'Alice'))
  costs[game] = CountedEventHistory.reads
end
assert(costs.values.all? { |cost| cost < 35 }, "History reads per move: #{costs.inspect}")
puts 'PASS immutable history lookup, equal IDs, unordered corrections, suffix-only certification, roundtrip, mutable copy'
