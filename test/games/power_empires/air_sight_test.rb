# frozen_string_literal: true
require_relative '../../../lib/power_empires/project_board'
require_relative '../../../lib/power_empires/mission_journal'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
include GameRoomPowerEmpires

def air_test_world(side=10,seats:3)
  p=MapProject.build(name:'Sight',width:9,height:9,metres:side)
  p.start_here(1,0,true)
  p.start_here(2,80,true)
  p.set_terrain(31,'cave')
  p.set_terrain(49,'ocean')
  p.set_terrain(50,'ocean')
  World.new(map:p.preview.map,starts:[0,80,8],teams:[0,1,0].first(seats),public_seats:seats,deposits:{},workers:1,seed:51,objective:->(*) {nil})
end

def listed?(w,seat,u)
  w.published_objects(seat,u.sector).any? { |r| r[0]==0 && r[1]==u.id }
end

%i[air_transport gunship].each do |kind|
  w=air_test_world
  aircraft=w.send(:lent_unit,0,kind,40)
  aircraft.plot=Terrain::CENTER
  archer=w.send(:lent_unit,1,:dark_archer,41)
  archer.plot=Terrain.point(-30,0) # 7 metres exactly
  assert(listed?(w,0,archer))
  assert(listed?(w,2,archer))
  aircraft.plot=Terrain.point(-1,0)
  assert(!listed?(w,0,archer))
  assert(!w.survey(2,41)[:counts].key?([1,:dark_archer]))
  assert(w.visible?(0,41))
  normal=w.send(:lent_unit,1,:archer,41)
  assert(listed?(w,0,normal))
  # Both coordinates matter, including diagonal sector boundaries.
  other=w.send(:lent_unit,1,:dark_archer,48)
  other.plot=Terrain.point(50,-50)
  aircraft.plot=Terrain::CENTER
  assert(!listed?(w,0,other))
  aircraft.plot=Terrain.point(-10,10)
  assert(listed?(w,0,other))
  sub=w.send(:lent_unit,1,:submarine,49)
  diagonal=w.send(:lent_unit,1,:submarine,50)
  assert_equal(kind==:air_transport,listed?(w,0,sub))
  assert(!listed?(w,0,diagonal))
  w.send(:reposition,aircraft,39,Terrain::CENTER)
  assert(!listed?(w,0,archer))
  w.send(:reposition,aircraft,40,Terrain::CENTER)
  assert(listed?(w,0,archer))
  w.send(:convert_entity,aircraft,1)
  assert(!listed?(w,0,archer))
  w.send(:convert_entity,aircraft,2)
  assert(listed?(w,0,archer))
  w.send(:kill,aircraft)
  assert(!listed?(w,0,archer))
  assert(w.instance_variable_get(:@air_scouts).values.all?(&:empty?))
end

# One observer must not leak cave contents through another observer's sight.
w=air_test_world
transport=w.send(:lent_unit,0,:air_transport,40)
gunship=w.send(:lent_unit,0,:gunship,40)
transport.plot=gunship.plot=Terrain.point(0,-49)
soldier=w.send(:lent_unit,1,:infantry,31)
hidden=w.send(:lent_unit,1,:dark_archer,31)
hidden.plot=Terrain.point(0,49)
assert_equal(:remembered,w.survey(0,31)[:visibility])
assert(!listed?(w,0,soldier))
assert(!listed?(w,2,hidden))
friend=w.send(:lent_unit,2,:infantry,31)
assert(listed?(w,0,soldier))
assert(!listed?(w,0,hidden))
w.send(:kill,friend)
assert(!listed?(w,0,soldier))
w.send(:sight_spell,0,31,1)
assert(listed?(w,0,hidden))
w.step
assert(!listed?(w,0,hidden))
assert(!w.visible?(0,31))

# Old journals can start with an aircraft on the map. A new game keeps
# the precise radius and the old one retains its original cave coverage.
archive=MissionJournal.new(air_test_world(seats:1),'sight',51).snapshot
assert_equal(15,archive['format'])
old=air_test_world(seats:1)
old.send(:lent_unit,0,:air_transport,40)
old_target=old.send(:lent_unit,1,:dark_archer,31)
log=MissionJournal.new(old,'sight',51)
log.load(archive.merge('format'=>10,'tick'=>0,'orders'=>[]))
until log.advance;end
assert(listed?(old,0,old_target))
assert_equal(10,log.snapshot['format'])
puts 'Aircraft detection, cave cover, flight, allies, transfers, sonar, spells and journal compatibility passed.'
