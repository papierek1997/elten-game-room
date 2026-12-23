# frozen_string_literal: true
require_relative '../../../lib/power_empires/mission_journal'
require_relative '../../../lib/power_empires/controls'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
include GameRoomPowerEmpires

def coastal_world(seed=42,seats:2)
  map=Terrain.new(6,2,types:[:plain]*6+[:sea]*6,passages:(6...11).map { |s| [s,s+1] })
  World.new(map:map,starts:[0,5],public_seats:seats,deposits:{},workers:1,seed:seed,gold:500,wood:500)
end

def visible_sub?(w,ship)
  w.published_objects(1,ship.sector).any? { |r| r[0]==0 && r[1]==ship.id }
end

def surfaced_ship(w,s=8)
  ship=w.send(:lent_unit,0,:submarine,s)
  assert_equal(:ok,Seat.new(w,0).order(:surface,[ship.id]))
  8.times { w.step }
  assert_equal(:surfaced,w.fleet_status(0,ship.id)[:depth])
  ship
end

# The launch is exposed for eight ticks. Changing depth preserves movement.
w=coastal_world
seat=Seat.new(w,0)
yard=w.send(:create,0,:shipyard,0)
%i[mill tower farm].each { |k| w.send(:create,0,k,0) }
w.send(:lent_unit,1,:boat,6)
used=seat.summary[:in_use]
assert_equal(3,Training::UNITS[:submarine][2])
assert_equal(3,TechTree.for.plans(:shipyard).find { |_,kind| kind==:submarine }[2][2])
assert_equal(:ok,seat.order(:train_once,[yard.id],:submarine))
assert_equal(3,seat.summary[:reserved])
Training::UNITS[:submarine][3].times { w.step }
assert_equal(used+3,seat.summary[:in_use])
assert_equal(0,seat.summary[:reserved])
ship=w.instance_variable_get(:@owned)[0].values.find { |u| u.kind==:submarine }
assert(ship)
assert_equal(:diving,seat.fleet_status(ship.id)[:depth])
assert_equal(:ok,seat.order(:move,[ship.id],7))
7.times { assert(visible_sub?(w,ship)); w.step }
assert(visible_sub?(w,ship))
w.step
assert(!visible_sub?(w,ship))
assert_equal(:submerged,seat.fleet_status(ship.id)[:depth])
assert_equal(:move,ship.order.first)
assert_equal(:selection,seat.order(:surface,[yard.id]))
assert_equal(:invalid,seat.order(:surface,[ship.id],7))
assert_equal(:ok,seat.order(:surface,[ship.id]))
assert(visible_sub?(w,ship))
assert_equal(:submarine_busy,seat.order(:submerge,[ship.id]))
8.times { w.step }
assert_equal(:move,ship.order.first)
64.times { w.step; break if ship.sector==7 }
assert_equal(7,ship.sector)

# Only two vacant housing places must prevent a new launch.
bank=Production.new(gold:80,wood:80,capacity:2)
bank.add(1,:shipyard,rally:nil)
assert_equal(:housing,bank.order_once(1,:submarine))
bank.legacy_submarine_price!
assert_equal(:ok,bank.order_once(1,:submarine))
assert_equal(1,bank.reserved)
assert(bank.cancel(1))
assert_equal(0,bank.reserved)
assert_equal(3,Training::UNITS[:submarine][2])

# Boarding may be requested from either side. The twelve places are shared.
w=coastal_world
seat=Seat.new(w,0)
ship=w.send(:lent_unit,0,:submarine,8)
crew=[:catapult,:catapult,:infantry,:archer,:mage].map { |k| w.send(:lent_unit,0,k,2) }
assert_equal(12,World::TRANSPORT[:submarine])
assert_equal(:surface_first,seat.order(:embark,crew.map(&:id),ship.id))
assert_equal(:surface_first,seat.order(:load_all,[ship.id],2))
assert_equal(:ok,seat.order(:surface,[ship.id]))
7.times { w.step }
assert_equal(:surface_first,seat.order(:load,[ship.id],crew.first.id))
w.step
assert_equal(:ok,seat.order(:embark,crew.map(&:id),ship.id))
assert_equal(:submarine_busy,seat.order(:submerge,[ship.id]))
150.times { w.step; break if crew.all?(&:aboard) }
assert(crew.all? { |u| u.aboard==ship.id })
assert_equal(0,w.send(:room_in,ship))
extra=w.send(:lent_unit,0,:infantry,2)
assert_equal(:passengers,seat.order(:load,[ship.id],extra.id))
assert_equal(:unavailable,seat.order(:deck_mode,[ship.id],:archers))
assert_equal(:unavailable,seat.order(:deck_assign,[ship.id],[0,crew[3].id]))
assert(!FleetRules.equipment(:submarine).include?(:deck_positions))
assert_equal(:ok,seat.order(:submerge,[ship.id]))
assert_equal(:surface_first,seat.order(:unload_here,[ship.id]))
8.times { w.step }
assert_equal(:surface_first,seat.order(:unload,[ship.id],2))
assert_equal(:surface_first,seat.order(:deliver,[ship.id],3))
assert_equal(:ok,seat.order(:move,[ship.id],9))
100.times { w.step; break if ship.sector==9 }
assert_equal(9,ship.sector)
assert_equal(:ok,seat.order(:surface,[ship.id]))
8.times { w.step }
assert_equal(:ok,seat.order(:unload_here,[ship.id]))
assert(crew.all?(&:aboard),'Passengers disembarked far from shore')
100.times { w.step; break if crew.none?(&:aboard) }
assert(crew.all? { |u| !u.aboard && u.sector==3 })
assert_equal(:surfaced,seat.fleet_status(ship.id)[:depth])
assert_equal(12,w.send(:room_in,ship))

# Only the submarine may fire. Three catapults in transport cannot bombard.
w=coastal_world
ship=surfaced_ship(w)
guns=3.times.map { w.send(:lent_unit,0,:catapult,2) }
assert_equal(:ok,Seat.new(w,0).order(:load_all,[ship.id],2))
120.times { w.step; break if guns.all?(&:aboard) }
assert(guns.all?(&:aboard))
enemy=w.send(:lent_unit,1,:boat,8)
enemy.plot=Terrain.point(0,-8)
before=guns.map(&:attack_at)
w.step
assert_equal(24,enemy.hp)
assert_equal(before,guns.map(&:attack_at))
assert_equal([],w.fleet_status(0,ship.id)[:slots])

def sink_sub(seed,state)
  w=coastal_world(seed)
  ship=surfaced_ship(w)
  ship.plot=Terrain.point(0,-48)
  crew=[:catapult,:catapult,:infantry,:infantry,:infantry,:infantry].map { |k| w.send(:lent_unit,0,k,2) }
  crew.each { |r| w.send(:board_rider,ship,r) }
  ship.plot=Terrain.point(0,-39) if state==:offshore # 1.08 m from the boarding point
  ship.plot=Terrain.point(0,-40) if state==:surfaced # 0.96 m
  if %i[diving submerged surfacing].include?(state)
    seat=Seat.new(w,0)
    seat.order(:submerge,[ship.id])
    8.times { w.step } unless state==:diving
    seat.order(:surface,[ship.id]) if state==:surfacing
  end
  destroyer=w.send(:lent_unit,1,:destroyer,8)
  destroyer.plot=Terrain.point(0,-8)
  ship.hp=4
  w.step
  assert(ship.hp<=0)
  w.send(:kill,destroyer,cancelled:true)
  9.times { w.step }
  survivors=w.roster(0).select { |r| crew.any? { |u| u.id==r[0] } }
  assert(survivors.all? { |r| r[2]==2 && !r[5] && w.owned_point(0,r[0]) })
  assert_equal(7-survivors.size,w.instance_variable_get(:@scores)[0][3])
  assert_equal(7-survivors.size,w.instance_variable_get(:@scores)[1][2])
  assert(!w.instance_variable_get(:@passengers).key?(ship.id))
  survivors.map(&:first)
end

%i[diving submerged surfacing offshore].each { |state| assert_equal([],sink_sub(42,state)) }
assert_equal(sink_sub(42,:surfaced),sink_sub(42,:surfaced))
rescues=20.times.map { |seed| sink_sub(seed,:surfaced) }
assert(rescues.any? { |r| r.size<3 } && rescues.any? { |r| r.size>3 })

# Save in mid-dive, then reconstruct the exact visibility transition.
w=coastal_world(42,seats:1)
ship=w.send(:lent_unit,0,:submarine,8)
journal=MissionJournal.new(w,'sub',42)
assert_equal(:ok,journal.controller.order(:surface,[ship.id]))
8.times { w.step }
assert_equal(:ok,journal.controller.order(:submerge,[ship.id]))
5.times { w.step }
restored=coastal_world(42,seats:1)
sub=restored.send(:lent_unit,0,:submarine,8)
copy=MissionJournal.new(restored,'sub',42)
copy.load(journal.snapshot)
until copy.advance; end
assert_equal(:diving,restored.fleet_status(0,sub.id)[:depth])
3.times { restored.step }
assert_equal(:submerged,restored.fleet_status(0,sub.id)[:depth])
puts 'Submarines: launch, depth, manual loading, combat, rescue, capacity and replay passed.'
