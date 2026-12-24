# frozen_string_literal: true
require_relative '../../../lib/power_empires/project_explorer'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

pe=GameRoomPowerEmpires
# Shores are generated from the same boundary as in play, including on
# sectors with no land passage, and never wrap at the map edge.
waters=pe::MapProject.build(name:'Shores',width:3,height:3,plots:20,paths:false)
waters.start_here(1,7,true)
waters.start_here(2,0,true)
waters.delete_meadow(4,1)
pinned=waters.feature_points(4).dup
%w[river lake sea ocean].each do |type|
  waters.change { waters.set_terrain(4,type) }
  assert_equal([],waters.feature_points(4))
  assert_equal([[1,0],[5,1],[7,2],[3,3]],waters.shore_edges(4))
  assert_equal([[4,2]],waters.shore_edges(1))
  assert_equal([1,3,5,7],waters.preview.shores(0,4,omniscient:true).sort)
  assert(waters.allows_kind?(4,:destroyer))
  assert(!waters.allows_kind?(4,:guard) && !waters.allows_kind?(4,:worker))
  assert_equal([],waters.preview.build_choices(0,4))
  waters.cells[5]['high']=true
  assert_equal([1,3,7],waters.preview.shores(0,4,omniscient:true).sort)
  assert_equal([],waters.shore_edges(5))
  assert(waters.restore)
  assert_equal(pinned,waters.feature_points(4))
end
coast=pe::MapProject.build(name:'Sea',width:3,height:1,terrain:'sea')
assert_equal([0,0,0],coast.cells.map { |c| c['plots'] })
coast.set_terrain(0,'plain')
assert_equal([[1,1]],coast.shore_edges(0))
coast.set_terrain(1,'bridge')
assert_equal([],coast.shore_edges(0))
coast.cells[1].merge!('type'=>'ford','mask'=>7,'plots'=>4)
copy=pe::MapProject.new(JSON.parse(JSON.generate(coast.data)))
assert_equal([5,0],copy.cells[1].values_at('mask','plots'))
waters.add_deposit(4,[1,80])
waters.cells[4]['army'] << [1,'farm',1,100]
waters.change { waters.set_terrain(4,'river') }
assert(waters.issues.include?([:deposit,4,nil]))
assert(waters.issues.include?([:terrain,4,1,:farm]))
assert(waters.restore)
%w[bridge ford].each do |crossing|
  area=pe::MapProject.build(name:'River',width:3,height:3)
  area.start_here(1,7,true)
  area.start_here(2,0,true)
  area.set_terrain(3,'river')
  area.set_terrain(4,crossing)
  area.set_terrain(5,'lake')
  assert_equal([],area.feature_points(4))
  assert_equal(crossing=='bridge',area.allows_kind?(4,:boat))
  %i[infantry watchpost guard cannon_tower earthwork wall gate].each { |k| assert(area.allows_kind?(4,k)) }
  %i[hall barracks shipyard].each { |k| assert(!area.allows_kind?(4,k)) }
  begin
    area.add_deposit(4,[1,120])
    raise 'A crossing should not allow deposits'
  rescue pe::MapProject::Invalid
    assert_equal([],area.cells[4]['nodes'])
  end
  assert_equal([4],pe::ProjectExplorer.new(area,[:infantry]).step(7,0))
  w=area.preview
  assert_equal(crossing=='bridge' ? 4 : nil,w.map.next_step(3,5,:water))
  assert_equal(4,w.map.next_step(7,1,:land))
  w.send(:create,0,:worker,4)
  assert_equal([],w.build_choices(0,4)-pe::MapProject::DEFENCES)
  assert(w.build_choices(0,4).include?(:gate))
end

# Isolate each engagement from starts, including when two targets share
# exactly the same coordinates on different levels.
require_relative '../../../lib/power_empires/controls'
bridge=pe::MapProject.build(name:'Bridge',width:5,height:5)
bridge.start_here(1,0,true)
bridge.start_here(2,24,true)
bridge.set_terrain(12,'bridge')
bridge.set_terrain(11,'river')
encounter=-> {
  w=bridge.preview
  w.legacy_opening!
  w
}
spawn=->(w,owner,kind,s=12,x=0) {
  u=w.send(:create,owner,kind,s)
  u.plot=pe::Terrain.point(x,0)
  u
}
%i[archer dark_archer infantry guard cannon_tower catapult gunship].each do |kind|
  w=encounter.call
  a=spawn.call(w,0,kind,12,-16)
  b=spawn.call(w,1,:destroyer,12,16)
  hp=[a.hp,b.hp]
  w.send(:combat)
  assert_equal(hp,[a.hp,b.hp],kind.to_s)
  assert_equal([nil,nil],[a.engaged_id,b.engaged_id],kind.to_s)
end
w=encounter.call
a=spawn.call(w,0,:gunship,12,-41)
b=spawn.call(w,1,:destroyer,11,45)
assert_equal(:ok,w.command(0,1,:focus_fire,[a.id],[11,b.kind,b.id]))
w.send(:reposition,b,12)
b.plot=pe::Terrain.point(-45,0)
w.send(:do_work,a)
assert_equal(nil,a.order)
assert_equal(:no_target,w.command(0,2,:focus_fire,[a.id],[12,b.kind,b.id]))
assert_equal(:no_target,w.command(1,1,:focus_fire,[b.id],[12,a.kind,a.id]))
[ [0,a],[1,b] ].each do |seat,u|
  client=pe::Controls.new(pe::Seat.new(w,seat))
  client.goto(12)
  client.select_one(u.id)
  assert(!client.actions.any? { |r| r[0]==:focus_fire })
end
w.send(:reposition,b,11)
b.plot=pe::Terrain.point(45,0)
w.send(:combat)
assert_equal([b.id,a.id],[a.engaged_id,b.engaged_id])
w=encounter.call
boat=spawn.call(w,0,:boat,12,45)
bow=spawn.call(w,0,:archer)
mage=spawn.call(w,0,:mage)
[bow,mage].each { |u| w.send(:board_rider,boat,u) }
w.send(:equip_unit,boat,:deck_positions)
w.send(:advance_decks)
w.instance_variable_set(:@tick,100)
guard=spawn.call(w,1,:guard,13,-45)
w.send(:combat)
assert_equal([nil,nil,guard.id],[guard.engaged_id,bow.engaged_id,mage.engaged_id])
w=encounter.call
boat=spawn.call(w,0,:boat,12,45)
archer=spawn.call(w,1,:archer,13,-45)
mage=spawn.call(w,1,:mage,13,-45)
necro=spawn.call(w,1,:necromancer,13,-45)
hp=boat.hp
w.send(:combat)
assert_equal([nil,boat.id,boat.id],[archer.engaged_id,mage.engaged_id,necro.engaged_id])
assert(boat.hp<hp)
[[:battleship,:boat,:infantry,11,48],[:cannon_tower,:infantry,:boat,12,-35]].each do |kind,target,other,sector,x|
  w=encounter.call
  shooter=spawn.call(w,0,kind,sector,x)
  v=spawn.call(w,1,target,12,6)
  bystander=spawn.call(w,1,other,12,6)
  hp=[v.hp,bystander.hp]
  w.send(:combat)
  assert_equal(v.id,shooter.engaged_id,kind.to_s)
  assert(v.hp<hp.first)
  assert_equal(hp.last,bystander.hp)
end
w=encounter.call
troop=spawn.call(w,1,:infantry)
boat=spawn.call(w,1,:boat)
hp=[troop.hp,boat.hp]
w.instance_variable_get(:@spell_fields)<<[12,:storm,12,pe::Terrain::CENTER,0]
w.send(:advance_magic)
assert(troop.hp<hp.first && boat.hp<hp.last)
# A stationary ship cannot trade shots with a tower on the bank.
# The pause is not a despawn timer. Magic and naval fire remain effective.
[:mage,:destroyer].each do |counter|
  w=encounter.call
  vessel=spawn.call(w,0,:destroyer,12,45)
  tower=spawn.call(w,1,:guard,13,-45)
  hp=[tower.hp,vessel.hp]
  240.times { w.step }
  assert_equal(hp,[tower.hp,vessel.hp])
  assert_equal(12,vessel.sector)
  assert_equal(nil,vessel.engaged_id)
  if counter==:mage
    spawn.call(w,1,counter,13,-46)
  else
    spawn.call(w,1,counter,12,24)
  end
  12.times { w.step }
  assert(vessel.hp<hp.last)
end

puts 'Bridge levels, focus, passengers, spells and splash passed.'

# A dragon keeps its identity. Only its effective movement and capabilities
# change, both on a local map and in observations sent to other seats.
caves=pe::MapProject.build(name:'Dragons',width:5,height:5)
caves.start_here(1,0,true)
caves.start_here(2,24,true)
caves.set_terrain(12,'cave')
caves.set_terrain(16,'ocean')
caves.cells[7]['mask']=1
walk=pe::ProjectExplorer.new(caves,[:walking_dragon])
assert_equal([12],walk.step(11,1))
assert_equal(1.0,walk.pace(12))
assert_equal([nil,:terrain,:walking_dragon],walk.step(11,2))
assert_equal([nil,:terrain,:dragon],pe::ProjectExplorer.new(caves,[:dragon]).step(11,1))
assert(!caves.available_kinds.include?(:walking_dragon))
w=caves.preview
w.legacy_opening!
d=spawn.call(w,0,:dragon,11)
id=d.id
client=pe::Controls.new(pe::Seat.new(w,0))
client.goto(11)
client.select_one(id)
assert(client.actions.include?([:fold_wings,nil,[id]]))
assert_equal(:air,d.medium)
assert_equal(:route,w.command(0,1,:move,[id],12))
assert_equal(:ok,w.command(0,2,:fold_wings,[id]))
11.times { w.step }
assert_equal(:air,d.medium)
assert_equal(:busy,w.command(0,3,:fold_wings,[id]))
w.step
assert_equal(:land,d.medium)
assert_equal(1.0,w.send(:own_stride,d)*w.map.sector_width/25.0)
assert(client.actions.include?([:spread_wings,nil,[id]]))
assert_equal(:route,w.command(0,4,:move,[id],16))
assert_equal(:ok,w.command(0,5,:move,[id],12))
80.times { w.step; break if d.sector==12 }
assert_equal(12,d.sector)
assert_equal(:cannot_take_off,w.command(0,6,:spread_wings,[id]))
assert_equal(:ok,w.command(0,7,:move,[id],13))
100.times { w.step; break if d.sector==13 }
assert_equal(13,d.sector)
assert_equal(:ok,w.command(0,8,:spread_wings,[id]))
5.times { w.step }
assert_equal(:ok,w.command(0,9,:stop,[id]))
12.times { w.step }
assert_equal(:land,d.medium)
assert_equal(:ok,w.command(0,10,:spread_wings,[id]))
12.times { w.step }
assert_equal(:air,d.medium)
assert_equal(1.75,(w.send(:own_stride,d)*w.map.sector_width/25.0).round(2))
assert_equal(id,d.id)
assert_equal(:ok,w.command(0,11,:move,[id],16))
160.times { w.step; break if d.sector==16 }
assert_equal(16,d.sector)
assert_equal(:cannot_land,w.command(0,12,:fold_wings,[id]))
assert_equal(:air,d.medium)
# Only eligible dragons change mode. A no-flight meadow also bars takeoff.
other=spawn.call(w,0,:dragon,6)
assert_equal(:ok,w.command(0,13,:fold_wings,[id,other.id]))
assert_equal(:ok,w.command(0,14,:modified,[other.id],[:move,7,1]))
100.times { w.step; break if other.sector==7 }
assert_equal([:air,:land,7],[d.medium,other.medium,other.sector])
assert_equal(:cannot_take_off,w.command(0,15,:spread_wings,[other.id]))
assert_equal(:ok,w.command(0,16,:move,[other.id],6))
100.times { w.step; break if other.sector==6 }
assert_equal(:ok,w.command(0,17,:spread_wings,[other.id]))
12.times { w.step }
assert_equal(:air,other.medium)

w=encounter.call
d=spawn.call(w,0,:dragon)
soldier=spawn.call(w,1,:infantry)
observer=pe::Controls.new(pe::Seat.new(w,1))
observer.goto(12)
observer.select_one(soldier.id)
target=[12,:dragon,d.id]
assert_equal(:selection,w.command(1,1,:focus_fire,[soldier.id],target))
assert(!observer.actions.any? { |r| r[0]==:focus_fire })
health=[d.hp,soldier.hp]
assert_equal(:ok,w.command(0,1,:fold_wings,[d.id]))
assert_equal(:selection,w.command(1,2,:fold_wings,[soldier.id]))
11.times { w.step }
assert_equal(health,[d.hp,soldier.hp])
w.step
# Infantry armor absorbs 0.5 on each hit, on the ground and from the air.
assert_equal(health.last-1.5,soldier.hp)
assert(d.hp<health.first)
assert_equal(:ok,w.command(1,3,:focus_fire,[soldier.id],target))
assert(observer.actions.any? { |r| r[0]==:focus_fire })
assert(w.published_objects(1,12).any? { |r| r[1]==d.id && r[10] })
assert_equal(:ok,w.command(0,2,:spread_wings,[d.id]))
12.times { w.step }
assert_equal(:air,d.medium)
assert_equal(nil,soldier.order)
hp=d.hp
4.times { w.step }
assert(d.hp>=hp) # airborne again and regenerating
assert_equal(health.last-5,soldier.hp)
assert(!observer.actions.any? { |r| r[0]==:focus_fire })

project=pe::MapProject.build(name:'Routes',width:3,height:2,stone:true)
check=->(kinds,seat=0) { pe::ProjectExplorer.new(project,kinds,seat:seat) }
assert_equal('A1',project.coordinate(3))
assert_equal('C2',project.coordinate(2))
assert_equal(2,project.issues.size)
project.change do
  project.start_here(1,3,true)
  project.start_here(2,2,true)
  project.cells[3]['nodes']=[[0,120],[1,30],[2,50]]
  project.cells[0]['army'] << [0,'guard',1,50]
  project.cells[3]['army'] << [1,'archer',3,75]
  project.cells[1]['army'] << [2,'wall',1,100,2]
end
assert_equal([],project.issues)
assert_equal([nil,:barrier],check.call([:worker]).step(1,1))
assert_equal([nil,:barrier],check.call([:worker],1).step(2,3))
assert(!project.barrier_choices(2).include?(1))
project.change { project.cells[1]['army'].first[1]='gate' }
assert_equal([nil,:barrier],check.call([:worker]).step(1,1))
assert_equal([1],check.call([:worker],1).step(2,3))
assert_equal([2],check.call([:dragon]).step(1,1))
assert_equal([nil,:edge],check.call([:worker]).step(3,3))
assert_equal([nil,:edge],check.call([:dragon]).step(3,2))
project.change { project.cells[3]['east']=nil }
assert_equal([nil,:closed],check.call([:infantry,:archer]).step(3,1))
assert_equal([4],check.call([:dragon]).step(3,1))
assert(project.restore)
project.change { project.set_terrain(4,'cave') }
assert_equal([nil,:terrain,:dragon],check.call([:dragon]).step(3,1))
assert_equal([4],check.call([:worker,:archer]).step(3,1))
assert_equal([nil,:terrain,:dragon],check.call([:rider,:dragon]).step(3,1))
assert_equal(check.call([:worker]).pace(3),check.call([:worker,:rider]).pace(3))
assert_equal(nil,project.preview.map.next_step(3,4,:air))
assert_equal(4,project.preview.map.next_step(3,4,:land))
before=JSON.generate(project.data)
world=project.preview
assert_equal('quarry',world.tree.layer)
assert_equal(0,world.summary(0)[:stone])
assert_equal(3,world.roster(0).count { |u| u[1]==:archer })
assert_equal((pe::World::TROOPS[:archer][0]*0.75).ceil,world.roster(0).find { |u| u[1]==:archer }[3])
ai=pe::Commander.new(pe::Seat.new(world,1),difficulty: :easy,seed:1)
100.times { ai.update; world.step }
assert_equal(before,JSON.generate(project.data))
assert_equal(0,project.preview.tick)

project.change do
  [3,4].each { |s| project.set_terrain(s,'ocean') }
  project.set_terrain(5,'ford')
end
ship=check.call([:boat,:destroyer])
assert_equal([4],ship.step(3,1))
assert_equal([nil,:terrain,:boat],ship.step(4,1))
assert_equal([nil,:terrain,:boat],ship.step(3,0))
assert_equal([nil,:terrain,:worker],check.call([:worker]).step(5,3))
assert(project.issues.any?)
assert(project.restore)
assert_equal(before,JSON.generate(project.data))
assert(project.restore(true))
assert(project.restore)
begin
  project.change { project.cells[2]['army']<<[1,'wall',1,100,1] }
  raise 'Duplicate barrier accepted'
rescue pe::MapProject::Invalid
  assert_equal(before,JSON.generate(project.data))
end
assert_equal([0,1,2,3,4,5],project.area(3,2))

layout=pe::MapProject.build(name:'Positions',width:2,height:1,plots:20)
layout.add_deposit(0,[0,100])
before=layout.feature_points(0)
layout.change { layout.delete_meadow(0,7) }
left=before.dup
left.delete_at(7)
assert_equal(left,layout.feature_points(0))
assert_equal(left.drop(1),pe::ProjectBoard.new(layout).map.plots[0])
assert_equal(before.first,pe::ProjectBoard.new(layout).objects[0].first[2])
assert_equal(left,pe::MapProject.new(JSON.parse(JSON.generate(layout.data))).feature_points(0))
layout.change { layout.add_deposit(0,[1,20]) }
assert_equal(left.drop(1),pe::ProjectBoard.new(layout).map.plots[0])
layout.change { layout.remove_deposits(0,1,1) }
assert_equal(left,layout.feature_points(0))
layout.change { layout.set_meadow_count(0,20) }
assert_equal(left,layout.feature_points(0).first(20))
layout.change { layout.set_meadow_count(0,19) }
layout.change { layout.remove_deposits(0) }
assert_equal(left.drop(1),layout.feature_points(0))
[[],[0]*19,Array.new(19) { |i| 10201+i }].each do |bad|
  begin
    layout.change { layout.cells[0]['points']=bad }
    raise 'Invalid coordinates accepted'
  rescue pe::MapProject::Invalid
    assert_equal(left.drop(1),layout.feature_points(0))
  end
end
puts 'Targeted meadow deletion preserves coordinates, including after deposit edits and reload.'

mission=pe::MapProject.build(name:'Through the cave',width:3,height:1,mission:true)
mission.start_here(1,0,false)
mission.cells[0]['army']<<[1,'worker',1,100]
mission.set_terrain(1,'cave')
assert_equal(:goal,mission.issues.first.first)
mission.data['goal']=2
w=mission.preview
assert_equal(:ok,w.command(0,1,:move,[w.roster(0).first.first],2))
250.times { w.step;break if w.outcome }
assert_equal(w.team_for(0),w.outcome)
assert_equal(0,mission.preview.tick)

pe::OriginalLayouts::SEATS.each_key do |id|
  copy=pe::MapProject.template(id,name:id)
  assert_equal([],copy.issues,id)
  trial=copy.preview
  assert(trial.seats.between?(2,8))
  trial.step
end
puts 'Map projects: 89 starting maps, editing, geometry, cave, water, flight, gates, walls, mission and bots passed.'
