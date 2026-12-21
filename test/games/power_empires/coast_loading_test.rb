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
puts 'Coasts: both sides, no land/water crossing, invalid shore rejection, nearest-first boarding and wire view passed.'
