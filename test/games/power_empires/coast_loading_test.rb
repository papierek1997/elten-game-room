require_relative '../../../lib/power_empires/match'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
map=pe::Terrain.new(4,2,types:[:plain]*4+[:sea]*4,passages:[[0,1],[1,2],[2,3]])
w=pe::World.new(map:map,starts:[0,3],deposits:{})
seat=pe::Seat.new(w,0)
boat=w.send(:lent_unit,0,:boat,4)
soldier=w.send(:lent_unit,0,:infantry,0)
assert_equal([0],w.shores(0,4))
assert_equal([4],w.shores(0,0))
assert_equal(:ok,seat.order(:contextual,[soldier.id,boat.id],[4,0,6,0]))
assert_equal([:position,0,pe::Terrain.point(0,48)],soldier.order)
assert_equal([:position,4,pe::Terrain.point(0,-48)],boat.order)
80.times { w.step }
assert_equal(0,soldier.sector); assert_equal(4,boat.sector)
assert_equal(:no_target,seat.order(:contextual,[soldier.id],[4,0,6,3]))
# Eight places: a nearby large unit that cannot fit is skipped, then a smaller
# nearby one wins over earlier-created units at the back of the sector.
8.times { w.send(:lent_unit,0,:archer,0).plot=pe::Terrain.point(0,-40) }
near=w.send(:lent_unit,0,:archer,0); near.plot=pe::Terrain.point(0,47)
boat.plot=pe::Terrain.point(0,-48)
assert_equal(:ok,seat.order(:load_all,[boat.id],0))
100.times { w.step }
assert_equal(boat.id,near.aboard,'Nearest archer was left behind')
assert_equal(boat.id,soldier.aboard,'Soldier waiting at shore was left behind')
assert_equal(8,w.instance_variable_get(:@passengers)[boat.id].values.sum)
assert_equal([0],pe::Match.new(w,%w[A B]).view('A',sector:4)['shores'])

# Revisit a charted coast after all friendly sight has left both sides.
map=pe::Terrain.new(8,2,types:[:plain]*8+[:sea]*8,passages:(0...7).map { |i| [i,i+1] })
w=pe::World.new(map:map,starts:[0,7],deposits:{})
seat=pe::Seat.new(w,0)
boat=w.send(:lent_unit,0,:boat,8)
soldier=w.send(:lent_unit,0,:infantry,0)
ids=[soldier.id,boat.id]
assert_equal(:unknown,seat.survey(11)[:visibility])
assert_equal(:no_target,seat.order(:contextual,ids,[11,0,6,3]))
assert_equal(:no_target,seat.order(:contextual,ids,[3,0,6,11]))
w.instance_variable_get(:@explored)[0][11]=true
assert_equal([],w.shores(0,11),'One known sector cannot reveal the neighbouring shoreline')
assert_equal(:no_target,seat.order(:contextual,ids,[11,0,6,3]))
assert_equal(:no_target,seat.order(:contextual,ids,[3,0,6,11]))
w.send(:reposition,boat,11)
assert_equal([3],seat.survey(11)[:shores])
w.send(:reposition,boat,8)
assert_equal(:remembered,seat.survey(3)[:visibility])
assert_equal(:remembered,seat.survey(11)[:visibility])
assert_equal([11],seat.survey(3)[:shores])
assert_equal([3],seat.survey(11)[:shores])
assert_equal([],w.shores(1,11),'An opponent inherited another team chart')
assert_equal(:no_target,seat.order(:contextual,ids,[11,0,6,12]))
assert_equal(:no_target,seat.order(:contextual,ids,[11,0,6,2]))
assert_equal(:no_target,seat.order(:contextual,ids,[3,0,4,2]))
assert_equal(:ok,seat.order(:contextual,ids,[3,0,6,11]))
assert_equal([:position,3,pe::Terrain.point(0,48)],soldier.order)
assert_equal([:position,11,pe::Terrain.point(0,-48)],boat.order)
400.times { w.step; break unless boat.order || soldier.order }
assert_equal([3,pe::Terrain.point(0,48)],[soldier.sector,soldier.plot])
assert_equal([11,pe::Terrain.point(0,-48)],[boat.sector,boat.plot])
puts 'Coasts: both sides, no land/water crossing, invalid shore rejection, nearest-first boarding and wire view passed.'
