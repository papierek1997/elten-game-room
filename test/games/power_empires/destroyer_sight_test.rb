# frozen_string_literal: true
require_relative '../../../lib/power_empires/mission_journal'
require_relative '../../../lib/power_empires/scenarios'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
include GameRoomPowerEmpires

def sea_battle(seats=4)
  types=[:plain]*5+[:ocean,:ocean,:bridge,:ocean,:ocean]+[:plain]*5
  map=Terrain.new(5,3,types:types,passages:[[6,7],[7,8]])
  World.new(map:map,starts:[0,4,10,14],teams:[0,1,0,3].first(seats),public_seats:seats,deposits:{},workers:1,seed:42)
end

def spotted?(w,seat,unit)
  w.published_objects(seat,unit.sector).any? { |r| r[0]==0 && r[1]==unit.id }
end

w=sea_battle
sub=w.send(:lent_unit,1,:submarine,7)
archer=w.send(:lent_unit,1,:dark_archer,7)
ship=w.send(:lent_unit,0,:destroyer,6)
ship.plot=Terrain.point(49,0)
sub.plot=Terrain.point(-49,0)
w.send(:lent_unit,3,:battleship,7)
assert(w.visible?(0,7) && !spotted?(w,0,sub),'Sonar crossed a sector boundary')
w.send(:reposition,ship,7,Terrain.point(49,0))
assert(spotted?(w,0,sub) && spotted?(w,2,sub),'Allies did not see the submarine under the bridge')
assert_equal(1,w.survey(2,7)[:counts][[1,:submarine]])
assert(!spotted?(w,3,sub) && !spotted?(w,0,archer),'Sonar exposed unrelated targets')
second=w.send(:lent_unit,2,:destroyer,7)
w.send(:kill,ship)
assert(spotted?(w,0,sub),'Losing one of two destroyers lost contact')
w.send(:convert_entity,second,3)
assert(!spotted?(w,0,sub) && spotted?(w,3,sub),'Sonar did not follow the new owner')
w.send(:reposition,second,8,Terrain::CENTER)
assert(!spotted?(w,3,sub))
w.send(:reposition,sub,8,Terrain::CENTER)
assert(spotted?(w,3,sub))
w.send(:kill,second)
assert(w.visible?(3,8) && !spotted?(w,3,sub))

# Same firing distance. Contact across the boundary requires a second detector.
w=sea_battle
ship=w.send(:lent_unit,0,:destroyer,6)
ship.plot=Terrain.point(30,0)
sub=w.send(:lent_unit,1,:submarine,7)
sub.plot=Terrain.point(-30,0)
w.step
assert_equal(43,sub.hp)
assert(ship.hp<43)
w.send(:reposition,ship,7,Terrain.point(10,0))
w.step
assert(sub.hp<43,'The destroyer did not engage the detected submarine')

# On the far side of the border the destroyer can only keep tracking a
# surfaced target. The last visible shot lands before the dive completes.
w=sea_battle
ship=w.send(:lent_unit,0,:destroyer,6)
sub=w.send(:lent_unit,1,:submarine,7)
ship.plot=Terrain.point(30,0)
sub.plot=Terrain.point(-30,0)
attacker=Seat.new(w,0)
crew=Seat.new(w,1)
focus=[7,:submarine,sub.id]
assert_equal(:no_target,attacker.order(:focus_fire,[ship.id],focus))
assert_equal(:ok,crew.order(:surface,[sub.id]))
8.times { w.step }
assert_equal(:ok,attacker.order(:focus_fire,[ship.id],focus))
assert_equal(:ok,crew.order(:submerge,[sub.id]))
hp=sub.hp
7.times { w.step }
assert(sub.hp<hp && spotted?(w,0,sub))
w.step
assert(!spotted?(w,0,sub))
assert_equal(nil,ship.order)
assert_equal(:no_target,attacker.order(:focus_fire,[ship.id],focus))

# Replay starts with both ships already on the map.
[11,12,13].each do |format|
  w=sea_battle(1)
  w.send(:lent_unit,0,:destroyer,6)
  sub=w.send(:lent_unit,1,:submarine,6)
  log=MissionJournal.new(w,'sea',42)
  log.load(log.snapshot.merge('format'=>format))
  until log.advance; end
  assert_equal(format>=12,spotted?(w,0,sub))
  assert_equal(format>=12 ? :submerged : nil,w.fleet_status(1,sub.id)[:depth])
  assert_equal(format>=12 ? 12 : nil,w.send(:capacity_of,sub))
  assert_equal(format>=13 ? 3 : 1,sub.places)
  assert_equal(format,log.snapshot['format'])
end
# The tidal marsh: adjacent cliffs used to be invisible from the water.
def tidal_pair(from,to,kind=:infantry)
  board=OriginalBoard.new('jl7',rng:Random.new(1))
  world=World.new(map:board.map,starts:[board.number('h3'),board.number('h13')],deposits:{},workers:1,seed:42)
  ship=world.send(:lent_unit,0,:destroyer,board.number(from))
  enemy=world.send(:lent_unit,1,kind,board.number(to))
  ship.plot=enemy.plot=Terrain::CENTER
  [world,ship,enemy]
end
%w[m10:m9 d2:d3 c5:c4].each do |route|
  w,ship,enemy=tidal_pair(*route.split(':'))
  assert_equal(1,w.map.height_at(enemy.sector))
  assert(spotted?(w,0,enemy))
  assert(w.survey(0,ship.sector)[:water_edges].include?(enemy.sector))
  assert(w.survey(0,enemy.sector)[:water_edges].include?(ship.sector))
  assert(!w.shores(0,ship.sector).include?(enemy.sector),'Sight turned a cliff into a landing')
  assert_equal(0,w.send(:elevation,ship,ship.sector))
  w.step
  assert_equal(0,ship.attack_at,'Fired too early from 12 metres')
  30.times { w.step; break if ship.attack_at.positive? }
  assert(ship.attack_at.positive?,'No automatic approach to a cliff')
  w.send(:kill,ship)
  assert_equal(:remembered,w.survey(0,enemy.sector)[:visibility])
end
%w[g8 h7].each do |start|
  w,ship,enemy=tidal_pair(start,'h8')
  sector=ship.sector
  if start=='g8'
    assert_equal(:ok,Seat.new(w,0).order(:focus_fire,[ship.id],[enemy.sector,enemy.kind,enemy.id]))
  end
  48.times { w.step; break if enemy.hp<15 }
  assert_equal(sector,ship.sector)
  assert(enemy.hp<15,'Failed to attack H8 from the sea')
end
w,ship,enemy=tidal_pair('h7','h8')
enemy.plot=Terrain.point(0,-40)
assert_equal(:route,Seat.new(w,0).order(:focus_fire,[ship.id],[enemy.sector,enemy.kind]))
30.times { w.step }
assert_equal(Terrain::CENTER,ship.plot)
enemy.plot=Terrain::CENTER
assert_equal(:ok,Seat.new(w,0).order(:hold,[ship.id]))
30.times { w.step }
assert_equal(Terrain::CENTER,ship.plot)
w,ship,enemy=tidal_pair('g8','h8',:dark_archer)
assert(!spotted?(w,0,enemy))
20.times { w.step }
assert_equal(Terrain::CENTER,ship.plot)
w,ship,enemy=tidal_pair('m10','m9')
w.legacy_coastal_rules!
assert(!spotted?(w,0,enemy))
puts 'Destroyer sight, cliff inspection, coastal combat, sonar and mission replay passed.'
