# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
setup=-> do
  w=r::World.new(map:r::Terrain.new(5,1,types:[:plain]*5,passages:(0...4).map { |i| [i,i+1] },sector_width:24),
    starts:[0,4],deposits:{},workers:1,seed:51,objective:->(*) {nil})
  w.instance_variable_get(:@known)[0][:conversion]=true
  priest=w.send(:lent_unit,0,:priest,2); priest.plot=20*101+50; priest.mana=200
  target=w.send(:lent_unit,1,:infantry,2); target.plot=70*101+50; target.order=[:hold]
  [w,r::Seat.new(w,0),priest,target]
end
w,seat,priest,target=setup.call
assert_equal(:ok,seat.order(:cast,[priest.id],[:conversion,2,:infantry,target.id]))
assert_equal(50,w.send(:available_mana,priest))
23.times { w.step }
assert_equal(1,target.seat)
w.step
assert_equal(0,target.seat)
assert_equal(:position,target.order.first)
assert_equal(1,w.instance_variable_get(:@events)[1].count { |e| e[1]==:lost })
assert_equal(0,w.instance_variable_get(:@events)[1].count { |e| e[1]==:conversion_attempt })
assert(w.send(:conversion_protected?,target,1,nil))
assert(!w.send(:conversion_protected?,target,1,[:focus_fire]))
8.times { w.step }
assert(!w.send(:conversion_protected?,target,1,nil))

w,seat,priest,target=setup.call
seat.order(:cast,[priest.id],[:conversion,2,:infantry,target.id])
priest.hp=3
10.times { w.step }
assert_equal(:converting,priest.order.first)
seat.order(:stop,[priest.id])
30.times { w.step }
assert_equal(1,target.seat)
assert(w.send(:available_mana,priest)<100)

w,seat,priest,target=setup.call
seat.order(:cast,[priest.id],[:conversion,2,:infantry,target.id])
target.plot=100*101+50
w.step
assert_equal(1,target.seat)
assert_equal(nil,priest.order)
assert(w.take_events(0).any? { |e| e[1]==:conversion_interrupted })

w,seat,priest,target=setup.call
ship=w.send(:lent_unit,1,:air_transport,2); ship.plot=target.plot
w.send(:board_rider,ship,target)
assert_equal(:no_target,seat.order(:cast,[priest.id],[:conversion,2,:air_transport,ship.id]))
assert_equal(200,w.send(:available_mana,priest))

w,seat,priest,target=setup.call
w.legacy_strategy_rules!
priest.plot=50*101+50
assert_equal(:ok,seat.order(:cast,[priest.id],[:conversion,2,:infantry,target.id]))
assert_equal(0,target.seat)
puts 'Conversion: timed ownership, paid interruption, range, empty carriers, loss notices, withdrawal and legacy rules.'
