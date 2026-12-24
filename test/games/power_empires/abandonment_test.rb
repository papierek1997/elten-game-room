# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(7,1,types:[:plain]*7,passages:(0...6).map { |i| [i,i+1] }),
  starts:[0,3,6],deposits:{},workers:5,seed:13)
guard=w.send(:create,1,:guard,3)
troops=w.instance_variable_get(:@owned)[1].values.select { |u| u.kind==:worker }
w.send(:board_rider,guard,troops.first)
ship=w.send(:lent_unit,1,:air_transport,3)
w.send(:board_rider,ship,troops.last)
before=w.instance_variable_get(:@scores).map(&:dup)
assert_equal(:ok,r::Seat.new(w,1).order(:resign,[]))
assert_equal(0,w.roster(1).size)
assert_equal(3,w.seats)
assert(w.abandoned?(guard))
assert_equal(nil,troops.first.aboard)
assert_equal(ship.id,troops.last.aboard)
assert_equal(nil,w.instance_variable_get(:@economies)[guard.seat].status(guard.id))
239.times { w.step }
assert(w.instance_variable_get(:@entities).key?(troops.first.id))
w.step
assert(w.instance_variable_get(:@entities).values.count { |u| w.abandoned?(u) && r::World::TROOPS.key?(u.kind) }<6)
960.times { w.step }
assert(!w.instance_variable_get(:@entities).values.any? { |u| w.abandoned?(u) && r::World::TROOPS.key?(u.kind) })
assert(w.instance_variable_get(:@entities).key?(guard.id))
assert_equal(before,w.instance_variable_get(:@scores).first(3))
assert_equal({},w.instance_variable_get(:@corpses))
assert_equal(nil,w.outcome)
assert(w.summary(1)[:eliminated])
puts 'Surrender: neutral inactive buildings, garrison release, passengers, five-minute silent desertion and remaining players.'
