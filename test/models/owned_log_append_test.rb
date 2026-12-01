require_relative '../support/model_contract'
require_relative '../../lib/game_snapshot'
require_relative '../../games/base'
include GameRoomTest::Assertions
s=GameRoomSnapshot
# A native correction may retain its ID but have a different payload. Only
# the append constructor owns the concatenation; an arbitrary full array must
# still prove the old rows. Exercise real identities rather than a time limit.
prefix=s::EventLog.from_owned((1..512).map{|i|{'__id'=>i,'sequence'=>i,'body'=>[i.to_s]}})
comparisons=0
meter=TracePoint.new(:c_call){|e|comparisons+=1 if e.method_id==:equal? && e.path.end_with?('game_snapshot.rb')}
later=meter.enable { s::EventLog.append_owned(prefix,[{'__id'=>515,'sequence'=>513,'body'=>['added']}]) }
assert(comparisons < 5 && later.indexed && later.next_sequence==514, 'An append walked the immutable prefix')
assert(later.row_for(511).equal?(prefix[510]) && later.row_for(515)['body'].first.frozen?)
assert(s::EventLog.append_owned(later,[]).equal?(later))
sparse=s::EventLog.append_owned(later,[{'__id'=>17,'sequence'=>514}])
assert(!sparse.indexed && sparse.last['__id']==17, 'Unsorted history was certified')
changed=Array.new(later);changed[5]={'__id'=>6,'sequence'=>6,'body'=>['replacement']}
replaced=s::EventLog.from_owned(changed,previous:later)
assert(replaced.row_for(6)['body']==['replacement'] && prefix.row_for(6)['body']==['6'])
raise 'No increase in retained byte budget' unless later.retained_bytes>prefix.retained_bytes
assert_raises(ArgumentError){s::EventLog.append_owned(prefix.dup.freeze,[{'__id'=>513}])}
# Use ordinary named structs for standalone Marshal and a separately mutable UI entry.
log=s::HistoryLog.from_owned([GameRoomGames::HistoryEntry.new(key:'old',event_id:4,text:'old')])
out=s::HistoryLog.appending(log)
assert_equal(1,out.length);assert(out.last.equal?(log.last))
fresh=GameRoomGames::HistoryEntry.new(key:'new',event_id:7,text:'new')
out << fresh;out.concat([GameRoomGames::HistoryEntry.new(key:'also',event_id:7,text:'also')])
assert_equal([4,7,7],out.map(&:event_id));assert_equal(3,out.size)
closed=out.finish
assert_equal(%w[new also],closed.for_event(7).map(&:text))
assert_equal(closed,Marshal.load(Marshal.dump(closed)))
assert(closed.direct_append_of?(log))
assert(!closed.direct_append_of?(log.dup.freeze) && !closed.direct_append_of?(s::Log.from_owned(log.to_a)))
assert(!Marshal.load(Marshal.dump(closed)).direct_append_of?(log))
generic=s::Log.from_owned([:one])
generic_child=s::Log.append_owned(generic,[:two])
assert(generic_child.direct_append_of?(generic) && !s::Log.append_owned(generic_child,[:three]).direct_append_of?(generic))
assert(!generic_child.direct_append_of?(s::Log.from_owned([:one])) && !generic_child.direct_append_of?(log))
assert_equal([4],log.map(&:event_id));assert(fresh.frozen? && fresh.text.frozen?)
puts 'PASS immutable tail: constant prefix checks, corrected rows, sparse indexes, budgets, builders and snapshots'
