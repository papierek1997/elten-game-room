# frozen_string_literal: true
require_relative '../../../lib/power_empires/project_explorer'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
m=pe::MapProject.build(name:'Gates',width:5,height:3)
m.start_here(1,10,true)
m.start_here(2,14,true)
m.set_terrain(7,'cave')
rows=m.cells[7]['army']
rows << [0,'massive_gate',1,90,2] << [0,'massive_gate',1,100,12] << [0,'archer',15,75]
original=JSON.generate(m.data)
2.times do |i|
  m.change { m.post_units(7,rows[i],1,:archer,4,nil,source:rows.last) }
end
assert_equal(7,rows.last[2])
assert_equal([['archer',4,75]],m.garrison(rows[0]))
assert_equal(4,m.used_posts(rows.first))
m.claim_on_entry(0,7)
saved=JSON.generate(m.data)
copy=pe::MapProject.new(JSON.parse(saved))
w=copy.preview
neutral=w.instance_variable_get(:@owned)[2].values
assert_equal(15,neutral.count { |u| u.kind==:archer })
assert_equal(8,neutral.count(&:aboard))
assert_equal(15,w.summary(2)[:in_use])
assert_equal([],w.take_events(2))
assert(!w.map.passable?(7,2,w.team_for(0)))
runner=w.instance_variable_get(:@owned)[0].values.last
w.send(:reposition,runner,7)
w.step
assert(w.map.passable?(7,2,w.team_for(0)))
assert_equal({massive_gate:2,archer:15},w.unit_acquisitions(0)[:converted])
assert_equal(18,w.summary(0)[:in_use])
assert_equal(8,neutral.count(&:aboard))
assert(neutral.all? { |u| u.seat==0 })
assert_equal(saved,JSON.generate(copy.data))
gate=neutral.first
assert_equal(:ok,w.command(0,1,:unload,[gate.id],7))
assert_equal(4,neutral.count(&:aboard))
assert(neutral.select { |u| u.kind==:archer }.all? { |u| u.hp==pe::World::TROOPS[:archer][0]*0.75 })
assert_raises(pe::MapProject::Invalid) { m.change { m.post_units(7,rows[0],1,:archer,1,nil,source:rows.last) } }
assert_equal(saved,JSON.generate(m.data))
m.restore
m.restore
assert_equal(original,JSON.generate(m.data))

forts=pe::MapProject.build(name:'Post',width:3,height:1)
forts.start_here(1,0,true)
forts.start_here(2,2,true)
army=forts.cells[1]['army']
army << [1,'watchpost',3,90] << [1,'rune_circle',1,100]
forts.change { forts.post_units(1,army.first,2,:catapult,1,100) }
assert_equal([0,4,0,0],army.map { |r| forts.used_posts(r) })
forts.change { forts.post_units(1,army.last,1,:mage,1,95) }
assert_equal(1,forts.used_posts(army.last))
assert_equal(2,forts.preview.roster(0).count { |u| u[5]&.first==:aboard })
forts.change { forts.release_posts(1,army[1],0,1) }
assert_equal([1,'catapult',1,100],army.last)
assert_equal([],forts.garrison(army[1]))
[['archer',1,100],['priest',2,100],['mage',1,0],['worker',-1,70],['dragon',1,90],['guard',1,90]].each do |bad|
  assert_raises(pe::MapProject::Invalid) { forts.change { forts.cells[1]['army'][3][5]['posts']=[bad] } }
end
assert_raises(pe::MapProject::Invalid) { forts.change { forts.cells[1]['army'][0][5]={'posts'=>[['catapult',2,100]]} } }
puts 'Project garrisons, occupants, capacity, ownership, release, save and undo passed.'
