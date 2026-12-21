require_relative '../../../lib/power_empires/match'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/controls'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
map=pe::Terrain.new(8,2,types:[:plain]*8+[:sea]*8,passages:(0...7).map { |s| [s,s+1] })
w=pe::World.new(map:map,starts:[0,7],deposits:{},gold:500,wood:500)
match=pe::Match.new(w,%w[A B]); seq=0
order=->(op,ids,target=nil) { match.receive('A',{'cmd'=>op,'ids'=>ids,'target'=>target,'n'=>(seq+=1)}).last }
yard=w.send(:create,0,:shipyard,0)
5.times { w.send(:create,0,:farm,0) }
w.send(:create,0,:forge,0); w.send(:create,0,:mill,0)
old=3.times.map { w.send(:lent_unit,0,:boat,8) }
assert_equal('ok',order.call('research',[yard.id],'hull'))
100.times { w.step }
assert_equal('ok',order.call('pause_research',[yard.id]))
remaining=w.factory(0,yard.id)[:paused_remaining]
assert_equal(500,remaining)
assert_equal('ok',order.call('train_once',[yard.id],'boat'))
45.times { w.step }
assert(!w.technologies(0)[:known].include?(:hull),'Paused research granted the technology')
before=w.roster(0).select { |r| r[1]==:boat }.map(&:first)
assert_equal(4,before.size)
assert(before.all? { |id| w.fleet_status(0,id)[:equipment].empty? })
assert_equal(500,w.factory(0,yard.id)[:paused_remaining])
assert_equal('ok',order.call('resume_research',[yard.id]))
499.times { w.step }
assert(!w.technologies(0)[:known].include?(:hull))
w.step
assert(w.technologies(0)[:known].include?(:hull))
assert_equal('ok',order.call('train_once',[yard.id],'boat'))
41.times { w.step }
new_id=(w.roster(0).select { |r| r[1]==:boat }.map(&:first)-before).first
assert_equal([:hull],w.fleet_status(0,new_id)[:equipment])
assert_equal(45,w.roster(0).find { |r| r.first==new_id }[3])
identity=old.map { |u| [u.id,u.unit_number,u.kind] }
assert_equal('ok',order.call('refit',old.map(&:id),'hull'))
w.step
assert_equal([true,true,false],old.map { |u| w.fleet_status(0,u.id)[:refit].last })
# New production claims one of the two places, retaining paid retrofit progress.
assert_equal('ok',order.call('train_once',[yard.id],'boat'))
w.step
assert_equal([true,false,false],old.map { |u| w.fleet_status(0,u.id)[:refit].last })
150.times { w.step }
assert_equal(identity,old.map { |u| [u.id,u.unit_number,u.kind] })
assert(old.all? { |u| w.fleet_status(0,u.id)[:equipment]==[:hull] && u.hp==45 })
balance=w.summary(0).values_at(:gold,:wood)
assert_equal('unavailable',order.call('refit',old.map(&:id),'hull'))
assert_equal(balance,w.summary(0).values_at(:gold,:wood))
assert_equal('selection',match.receive('B',{'cmd'=>'refit','ids'=>[old.first.id],'target'=>'hull','n'=>1}).last)

# Paused projects can be cancelled once, or lost with their laboratory.
assert_equal('ok',order.call('research',[yard.id],'fireproof'))
assert_equal('ok',order.call('pause_research',[yard.id]))
balance=w.summary(0).values_at(:gold,:wood)
assert_equal('ok',order.call('cancel_job',[yard.id],'research'))
assert_equal([balance[0]+20,balance[1]+30],w.summary(0).values_at(:gold,:wood))
assert(!w.technologies(0)[:researching].key?(yard.id))
assert_equal('unavailable',order.call('cancel_job',[yard.id],'research'))

# An empty earthwork remains open; a garrison controls it until a wall is built.
worker=w.roster(0).find { |r| r[1]==:worker }.first
assert(!w.build_choices(0,0).include?(:wall))
assert_equal('ok',order.call('build',[worker],['earthwork',0,1]))
earth=w.instance_variable_get(:@entities).values.find { |u| u.kind==:earthwork }
assert(map.passable?(0,1,1))
400.times { break unless earth.unfinished; w.step }
assert(!earth.unfinished)
assert(map.passable?(0,1,1))
assert_equal('ok',order.call('embark',[worker],earth.id))
w.step
assert(!map.passable?(0,1,1))
assert(map.passable?(0,1,0))
w.send(:create,0,:keep,0)
assert_equal('ok',order.call('upgrade',[earth.id],'wall'))
assert(!map.passable?(0,1,1))
240.times { w.step }
assert_equal(:wall,earth.kind)
assert_equal(500,earth.hp)
puts 'Fleet economy: pause/recruit/resume, inherited equipment, two berths, group refit, refunds and earthwork passage passed.'
