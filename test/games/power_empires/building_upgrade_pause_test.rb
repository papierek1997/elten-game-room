require_relative '../../../lib/power_empires/match'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/controls'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
w=pe::World.new(map:pe::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),starts:[0,3],deposits:{},gold:500,wood:500)
seat=pe::Seat.new(w,0)
5.times { w.send(:create,0,:farm,0) }
hall=w.instance_variable_get(:@owned)[0].values.find { |u| u.kind==:hall }
w.send(:create,0,:barracks,0)
w.send(:create,0,:forge,0)
w.send(:create,0,:stables,0)
controls=pe::Controls.new(seat); controls.directory_select([hall.id])
assert_equal(:ok,seat.order(:upgrade,[hall.id],:keep))
100.times { w.step }
assert(controls.actions.any? { |a| a.first==:pause_upgrade })
balance=w.summary(0).values_at(:gold,:wood)
assert_equal(:ok,seat.order(:pause_upgrade,[hall.id]))
remaining=seat.factory(hall.id)[:upgrade_remaining]
assert_equal(balance,w.summary(0).values_at(:gold,:wood))
assert_equal(:unavailable,seat.order(:pause_upgrade,[hall.id]))
2.times { assert_equal(:ok,seat.order(:train_once,[hall.id],:worker)) }
10.times { w.step }
assert_equal(remaining,seat.factory(hall.id)[:upgrade_remaining])
assert_equal(:hall,hall.kind)
assert(controls.actions.any? { |a| a.first==:resume_upgrade })
assert_equal(:ok,seat.order(:resume_upgrade,[hall.id]))
assert(seat.factory(hall.id)[:upgrade_resuming])
assert_equal(:unavailable,seat.order(:resume_upgrade,[hall.id]))
while seat.factory(hall.id)[:training]; w.step; end
assert_equal(1,seat.factory(hall.id)[:queued],'Pending recruit was lost or started before upgrade')
assert_equal(:hall,hall.kind)
assert_equal(:upgrading,seat.order(:train_once,[hall.id],:worker))
(remaining-1).times { w.step }
assert_equal(:hall,hall.kind)
w.step
assert_equal(:keep,hall.kind)
assert_equal(:worker,seat.factory(hall.id)[:training],'Paid recruit did not resume after rebuilding')
assert_equal(0,seat.factory(hall.id)[:queued])
100.times { w.step }
# Paused upgrades cancel once, without cancelling the active recruit.
w.tree.list(:castle,'requirements').each { |k| w.send(:create,0,k,0) if pe::World::BUILDINGS.key?(k) && k!=:keep }
assert_equal(:ok,seat.order(:upgrade,[hall.id],:castle))
assert_equal(:ok,seat.order(:pause_upgrade,[hall.id]))
assert_equal(:ok,seat.order(:train_once,[hall.id],:worker))
balance=w.summary(0).values_at(:gold,:wood)
price=pe::TechTree.upgrade_cost(:keep,:castle)
assert_equal(:ok,seat.order(:cancel_job,[hall.id],:upgrade))
assert_equal([balance[0]+price[0],balance[1]+price[1]],w.summary(0).values_at(:gold,:wood))
assert_equal(:worker,seat.factory(hall.id)[:training])
assert_equal(:unavailable,seat.order(:cancel_job,[hall.id],:upgrade))
100.times { w.step }
assert_equal(:ok,seat.order(:upgrade,[hall.id],:castle))
assert_equal(:ok,seat.order(:pause_upgrade,[hall.id]))
balance=w.summary(1).values_at(:gold,:wood)
w.send(:convert_entity,hall,1)
assert_equal(balance,w.summary(1).values_at(:gold,:wood))
assert(!w.instance_variable_get(:@paused_upgrades).key?(hall.id))
assert(!w.instance_variable_get(:@resume_upgrades).key?(hall.id))
puts 'Building upgrade pause: retained cost/time, current-level recruitment, resume priority, paid queue, cancellation and capture passed.'
