# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/controls'
require_relative '../../../lib/power_empires/project_explorer'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
include GameRoomPowerEmpires

def dragon_world
  World.new(map:Terrain.new(7,1,types:[:plain]*7,passages:(0...6).map { |i| [i,i+1] },sector_width:12),
    starts:[0,6],deposits:{},workers:1,seed:51,objective:->(*) {nil})
end

def advance_to(w,tick)
  raise 'time went backwards' if tick<w.tick
  (tick-w.tick).times { w.step }
  assert_equal(tick,w.tick)
end

def dragon_stats(w,u)
  weapon=w.send(:active_weapon,u)
  speed=(w.send(:own_stride,u)*w.map.sector_width/25.0).round(2)
  [u.dragon_stage,u.places,w.send(:maximum_health,u),weapon.power,
    (weapon.max*w.map.sector_width/100.0).round,weapon.period/4.0,speed]
end

# Stagger hatching, keep the same number, preserve missing HP, and wait
# for a vacancy. A paid recruit already reserves the only remaining place.
w=dragon_world
bank=w.instance_variable_get(:@economies).first
bank.change_capacity(7)
advance_to(w,13)
a,b=2.times.map { w.send(:lent_unit,0,:dragon,1) }
number=a.unit_number
assert_equal([0,3,30,4,4,4,1.75],dragon_stats(w,a))
advance_to(w,1452)
assert_equal(0,a.dragon_stage)
a.hp=24
w.step
assert_equal(34,a.hp)
assert_equal([1,3,40,4,5,3.5,2.0],dragon_stats(w,a))
advance_to(w,3612)
assert_equal(1,a.dragon_stage)
hall=w.roster(0).find { |r| r[1]==:hall }.first
assert_equal(:ok,w.command(0,1,:train_once,[hall],:worker))
assert_equal([7,1,8],[bank.occupied,bank.reserved,bank.capacity])
w.step
assert_equal([1,1],[a.dragon_stage,b.dragon_stage])
assert(w.automation_flags(0,a.id)[6])
bank.change_capacity(1)
advance_to(w,3617)
assert_equal([2,4,55,6,6,3,2.25],dragon_stats(w,a))
assert_equal([1,true],[b.dragon_stage,b.growth_waiting])
assert_equal([8,1,9],[bank.occupied,bank.reserved,bank.capacity])
assert_equal(number,a.unit_number)
assert_equal(:ok,w.command(0,2,:fold_wings,[a.id]))
12.times { w.step }
assert_equal([2,4,55,3,4,4,1.0],dragon_stats(w,a))
assert_equal(55,Controls.new(Seat.new(w,0)).maximum_health(w.roster(0).find { |r| r[0]==a.id }))
advance_to(w,14412)
assert_equal([2,1],[a.dragon_stage,b.dragon_stage])
w.step
assert_equal([3,4,70,3.5,4,4,1.0],dragon_stats(w,a))
assert_equal([9,0,9],[bank.occupied,bank.reserved,bank.capacity])
assert_equal(:ok,w.command(0,3,:spread_wings,[a.id]))
12.times { w.step }
assert_equal([3,4,70,7,7,2,2.5],dragon_stats(w,a))
shooter=w.send(:lent_unit,1,:archer,5)
assert_equal(1.0,w.send(:hit_damage,shooter,a,2.5))
assert_equal(2.0,w.send(:hit_damage,shooter,b,2.5))
w.send(:kill,a)
assert_equal(5,bank.occupied)
5.times { w.step }
assert_equal([3,4,6],[b.dragon_stage,b.places,bank.occupied])
w.send(:kill,b)
assert_equal(2,bank.occupied)
assert(w.instance_variable_get(:@growing_dragons).empty?)

# Summoned dragons are never scheduled for growth and expire on time.
w=dragon_world
w.instance_variable_get(:@known).first[:summon_dragon]=true
mage=w.send(:lent_unit,0,:mage,1)
mage.mana=200
assert_equal(:ok,w.command(0,1,:cast,[mage.id],[:summon_dragon,1]))
young=w.instance_variable_get(:@owned).first.values.select { |u| u.kind==:dragon }
assert_equal(2,young.size)
assert(w.instance_variable_get(:@growing_dragons).empty?)
advance_to(w,479)
assert(young.all? { |u| u.dragon_stage==0 && w.instance_variable_get(:@entities)[u.id] })
w.step
assert(young.none? { |u| w.instance_variable_get(:@entities)[u.id] })

# Four mature dragons weigh 16. A remote recall can carry exactly three.
w=dragon_world
bank,other=w.instance_variable_get(:@economies)
bank.change_capacity(30)
dragons=4.times.map { w.send(:lent_unit,0,:dragon,5) }
advance_to(w,3600)
assert_equal(17,bank.occupied)
mage=w.send(:lent_unit,0,:mage,0)
w.instance_variable_get(:@known).first[:recall]=true
mage.mana=200
assert_equal(:ok,w.command(0,1,:cast,[mage.id],[:recall,5]))
assert_equal(3,dragons.count { |u| u.sector==0 })
d=dragons.find { |u| u.sector==5 }
old_id=d.id
w.send(:convert_entity,d,1)
assert_equal([16,5],[bank.occupied,other.occupied])
assert_equal([old_id,2,4],[d.id,d.dragon_stage,d.places])
w.send(:kill,d)
assert_equal(1,other.occupied)
# Two dragons sharing a footprint, two allied observers, one cave, one sea.
m=MapProject.build(name:'Dragons',width:9,height:9)
m.start_here(1,0,true)
m.start_here(2,80,true)
m.cells[31]['high']=true
m.set_terrain(41,'cave')
m.set_terrain(32,'ocean')
w=World.new(map:m.preview.map,starts:[0,80,8],teams:[0,1,0],deposits:{},workers:1,seed:51,objective:->(*) {nil})

w.instance_variable_get(:@economies).first.change_capacity(50)
base=w.visible_sectors(0).to_a
a,b=2.times.map { w.send(:lent_unit,0,:dragon,40) }
a.plot=b.plot=Terrain::CENTER
enemies=[]
place=->(kind,s,x=0,y=0) do
  u=w.send(:lent_unit,1,kind,s)
  u.attack_at=20000
  u.plot=Terrain.point(x,y)
  enemies<<u
  u
end
a.attack_at=b.attack_at=20000
# An adjacent, distant corner is more than 24 m away. A dragon must
# never lose sight of it when gaining a radius at the next stage.
corner=place.call(:infantry,30,-50,-50)
near=place.call(:dark_archer,40,0,0)
far=place.call(:dark_archer,40,45,45)
cave=place.call(:dark_archer,41)
sub=place.call(:submarine,32)
edge=place.call(:dark_archer,38,50)
beyond=place.call(:dark_archer,38,49)
archers=[-50,-25,0,25,50].map { |x| place.call(:archer,42,x) }
previous=[]
[0,1440,3600,14400].each_with_index do |time,stage|
  advance_to(w,time)
  assert_equal([stage,stage],[a.dragon_stage,b.dragon_stage])
  report=w.survey(0,41)
  assert_equal(:cave,report[:terrain])
  assert_equal(stage==3 ? :visible : :remembered,report[:visibility])
  assert_equal(stage==3,report.key?(:counts))
  seen=w.visible_sectors(0)-base
  assert(seen.include?(31)) # high ground
  assert_equal(w.visible_sectors(0),w.visible_sectors(2))
  seen_ids=->(seat) { seen.flat_map { |s| w.published_objects(seat,s).filter_map { |r| r[1] if r[0]==0 && r[2]==1 } }.sort }
  current=seen_ids.call(0)
  assert_equal(current,seen_ids.call(2))
  assert_equal([],previous-current)
  previous=current
  assert(current.include?(corner.id))
  assert_equal(stage>=2,current.include?(near.id))
  [far,cave,sub,edge].each { |u| assert_equal(stage==3,current.include?(u.id)) }
  assert(!current.include?(beyond.id))
  count=[0,0,1,3].fetch(stage)
  assert_equal(archers.first(count).map(&:id),current & archers.map(&:id))
  if stage>=2
    assert_equal(count,w.survey(2,42)[:counts][[1,:archer]])
    assert_equal(nil,w.target_point(0,42,[:entity,archers.last.id]))
    assert_equal(5,w.survey(0,42,omniscient:true)[:counts][[1,:archer]])
  end
  if stage==2
    # 6.96 m and 7.08 m on opposite sides of the detection boundary.
    sub.plot=Terrain.point(-50,50)
    w.send(:reposition,a,31,Terrain.point(-8,50))
    assert(w.survey(0,32)[:counts].key?([1,:submarine]))
    w.send(:reposition,a,31,Terrain.point(-9,50))
    assert(!w.survey(0,32)[:counts].key?([1,:submarine]))
    w.send(:reposition,a,40,Terrain::CENTER)
    sub.plot=Terrain::CENTER
  end
end

# A second source can leave without removing the first one's coverage.
w.send(:finish_wings,b,true)
assert_equal(1,w.survey(2,41)[:counts][[1,:dark_archer]])
w.send(:kill,b)
assert_equal(3,w.survey(0,42)[:counts][[1,:archer]])
# Different points within a single sector change what the team can see.
w.send(:walk_to,a,Terrain.point(-25,0),0)
assert_equal(2,w.survey(0,42)[:counts][[1,:archer]])
w.send(:reposition,a,40,Terrain::CENTER)
w.audio_listener(0,42)
w.take_activity(0)
w.send(:activity,42,:hoof,archers.last.plot,source:archers.last)
w.send(:activity,42,:walk_wood,archers.first.plot,source:archers.first)
w.step
audio=w.take_activity(0)
assert(audio.any? { |pair| pair[1]==:walk_wood })
assert(audio.none? { |pair| pair[1]==:hoof })
w.send(:finish_wings,a,true)
assert(!w.visible?(0,31))
assert(!w.visible?(0,42))
assert_equal(3,w.survey(0,42)[:last_contacts][[1,:archer]])
assert(w.visible?(0,41))
assert(!w.survey(0,41)[:counts].key?([1,:dark_archer]))
assert(w.instance_variable_get(:@dragon_views)[0].empty?)
w.send(:finish_wings,a,false)
assert_equal(1,w.survey(0,41)[:counts][[1,:dark_archer]])
w.send(:convert_entity,a,1)
assert_equal(base.sort,w.visible_sectors(0).sort)
assert(w.instance_variable_get(:@dragon_views)[0].empty?)
assert(w.instance_variable_get(:@dragon_views)[1].key?(42))
w.send(:convert_entity,a,0)
w.send(:reposition,a,0,Terrain::CENTER)
assert(!w.visible?(2,40))
assert(!w.visible?(2,80))
w.send(:kill,a)
assert_equal(base.sort,w.visible_sectors(2).sort)
assert(w.instance_variable_get(:@dragon_views).values.all?(&:empty?))
assert(w.instance_variable_get(:@dragon_coverage).empty?)
puts 'Dragon range, caves, teams, stealth and overlapping flight coverage passed.'

puts 'Dragon ages, health, wings, reservations, summoning, recall and conversion passed.'
