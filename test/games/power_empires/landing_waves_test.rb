# frozen_string_literal: true
require_relative '../../../lib/power_empires/mission_journal'
require_relative '../../../lib/power_empires/scenarios'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
include GameRoomPowerEmpires

def landing_fixture(kind,types,at:-48,seed:42)
  map=Terrain.new(6,2,types:[:plain]*6+[:sea]*6,passages:(0...5).map { |s| [s,s+1] })
  w=World.new(map:map,starts:[0,5],public_seats:1,deposits:{},workers:1,seed:seed)
  seat=Seat.new(w,0)
  ship=w.send(:lent_unit,0,kind,kind==:air_transport ? 2 : 8)
  if kind==:submarine
    assert_equal(:ok,seat.order(:surface,[ship.id]))
    8.times { w.step }
  end
  ship.plot=Terrain.point(0,at)
  crew=types.map { |k| w.send(:lent_unit,0,k,0) }
  crew.each { |u| w.send(:board_rider,ship,u,initial:true) }
  [w,seat,ship,crew]
end

%i[boat air_transport submarine].each do |kind|
  size=kind==:submarine ? 12 : 8
  w,seat,ship,crew=landing_fixture(kind,[:infantry]*size)
  assert_equal(:ok,seat.order(:unload_here,[ship.id]))
  size.times do |i|
    assert_equal(:ok,seat.order(:unload,[ship.id],2)) # repeated Enter
    assert_equal(:submarine_busy,seat.order(:submerge,[ship.id])) if kind==:submarine
    w.step
    assert_equal((i+1).div(4)*4,crew.count { |u| !u.aboard })
  end
  assert_equal(nil,ship.order)
  assert(crew.all? { |u| u.sector==2 })
  assert_equal(0,w.take_events(0).count { |r| r[1]==:unload_blocked })
end

# Mixed loads are packed by occupied places, not headcount. The two
# archers who boarded first keep shooting through the first landing.
w,seat,ship,crew=landing_fixture(:boat,[:archer]*4+[:infantry]*4)
w.send(:equip_unit,ship,:deck_positions)
16.times { w.step }
assert_equal(:ok,seat.order(:unload_here,[ship.id]))
4.times { w.step }
assert(crew.last(4).none?(&:aboard))
assert(crew.first(4).all?(&:aboard))
assert_equal(2,crew.first(4).count { |u| w.send(:passenger_can_fire?,u,ship) })
target=w.send(:lent_unit,1,:infantry,2)
target.plot=Terrain.point(0,30)
w.step
assert(crew.first(2).all? { |u| u.aboard && u.attack_at>w.tick })
assert_equal(:ok,seat.order(:stop,[ship.id]))
8.times { w.step }
assert_equal(4,crew.count(&:aboard))
w.send(:kill,ship)
assert_equal(crew.last(4).map(&:id),crew.map(&:id) & w.roster(0).map(&:first))

# If there is room in the first wave, unload the archers who are not
# covering the landing before touching either occupied firing position.
w,seat,ship,crew=landing_fixture(:boat,[:archer]*4+[:infantry]*2)
w.send(:equip_unit,ship,:deck_positions)
16.times { w.step }
assert_equal(:ok,seat.order(:unload_here,[ship.id]))
4.times { w.step }
assert_equal(crew.first(2).map(&:id),crew.select(&:aboard).map(&:id))
assert(crew.first(2).all? { |u| w.send(:passenger_can_fire?,u,ship) })
4.times { w.step }
assert(crew.none?(&:aboard))

w,seat,ship,crew=landing_fixture(:submarine,[:catapult]*3)
assert_equal(:ok,seat.order(:unload,[ship.id],2))
3.times do |n|
  3.times { w.step }
  assert_equal(n,crew.count { |u| !u.aboard })
  w.step
  assert_equal(n+1,crew.count { |u| !u.aboard })
end

# Starting a return trip from the landing point has the same clock.
w,seat,ship,crew=landing_fixture(:boat,[:infantry]*8)
assert_equal(:ok,seat.order(:deliver,[ship.id],2))
8.times do |i|
  w.step
  assert_equal((i+1).div(4)*4,crew.count { |u| !u.aboard })
end
assert_equal(:return_delivery,ship.order.first)

# A delivery must not return after just one wave. If the landing fills up,
# only passengers who actually made it ashore leave the ship.
w,seat,ship,crew=landing_fixture(:boat,%i[archer infantry rider catapult])
origin=[ship.sector,ship.plot]
assert_equal(:ok,seat.order(:deliver,[ship.id],3))
150.times { break unless crew.all?(&:aboard); w.step }
assert_equal([:catapult],crew.select(&:aboard).map(&:kind))
assert_equal(:deliver,ship.order.first)
141.times { w.send(:lent_unit,0,:worker,3) }
200.times { break unless ship.order; w.step }
assert_equal(nil,ship.order)
assert_equal(origin,[ship.sector,ship.plot])
assert_equal([:catapult],crew.select(&:aboard).map(&:kind))
assert_equal(1,w.take_events(0).count { |r| r[1]==:unload_blocked })

# On the tidal marsh a boat at the far end of L5 must physically sail to
# L4. The landing timer starts on arrival, not on entering the water tile.
board=OriginalBoard.new('jl7',rng:Random.new(1))
land=board.number('l4')
%i[unload unload_here deliver].each do |action|
  w=World.new(**Scenarios.skirmish('jl7',8,seed:1,speed:4))
  ship=w.send(:lent_unit,0,:boat,board.number('l5'))
  ship.plot=Terrain.point(0,-48)
  u=w.send(:lent_unit,0,:archer,land)
  w.send(:board_rider,ship,u)
  assert_equal(:ok,Seat.new(w,0).order(action,[ship.id],action==:unload_here ? nil : land))
  100.times do
    assert(u.aboard)
    break if w.send(:at_boarding_shore?,ship,land)
    w.step
  end
  assert(w.send(:at_boarding_shore?,ship,land))
  3.times { w.step;assert(u.aboard) }
  w.step
  assert_equal([nil,land],[u.aboard,u.sector])
end

# While the second wave is landing at home, the timber next to the hall
# must not lure the first wave away from its regular gold shuttle.
%i[boat air_transport].each do |kind|
  types=kind==:boat ? %i[plain ocean ocean plain plain plain] : [:plain]*6
  map=Terrain.new(6,1,types:types,passages:(0...5).map { |i| [i,i+1] })
  w=World.new(map:map,starts:[0,5],deposits:{3=>[12,0],0=>[0,50]},workers:1,seed:4,objective:->(*) {nil})
  ship=w.send(:lent_unit,0,kind,kind==:boat ? 1 : 0)
  crew=6.times.map { w.send(:lent_unit,0,:worker,0) }
  crew.each { |u| w.send(:board_rider,ship,u,initial:true) }
  bank=w.instance_variable_get(:@economies)[0]
  gold=bank.gold
  w.instance_variable_get(:@charted_deposits)[0][3]=true
  assert_equal(:ok,Seat.new(w,0).order(:shuttle,[ship.id],[3,0]))
  departures=[]
  800.times do
    phase=ship.order[3]
    w.step
    break unless ship.order
    departures<<crew.count(&:aboard) if phase==:drop && ship.order[3]==:out
  end
  assert_equal([6],departures)
  assert_equal(nil,ship.order)
  assert(crew.none?(&:aboard))
  assert_equal(12,bank.gold-gold)
end

# A checkpoint during the landing preserves both the crew and next wave.
create=-> {
  world,_,carrier,riders=landing_fixture(:boat,[:infantry]*8)
  [world,MissionJournal.new(world,'landing',42),carrier,riders]
}
w,log,ship,crew=create.call
assert_equal(:ok,log.controller.order(:unload,[ship.id],2))
6.times { w.step }
saved=JSON.parse(JSON.generate(log.snapshot))
[13,14].each do |format|
  copy,replay,other,riders=create.call
  replay.load(saved.merge('format'=>format))
  until replay.advance(budget:2); end
  assert_equal(format==13 ? 0 : 4,riders.count(&:aboard))
  2.times { copy.step }
  assert_equal(0,riders.count(&:aboard))
  assert_equal(nil,other.order)
end
puts 'Timed landings: shore, deck cover, capacity, interruption, casualties, delivery and replay passed.'
