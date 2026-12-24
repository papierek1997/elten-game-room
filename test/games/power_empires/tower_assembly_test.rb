# frozen_string_literal: true
require_relative '../../support/duck_challenge_native'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),
  starts:[0,3],deposits:{},workers:1,gold:1000,wood:1000)
seat=r::Seat.new(w,0)
said=[]
field=r::Playfield.new(seat,announce:->(s){said<<s},choose:->(*){nil},objective:->{''},confirm:->(*){true})
view=field.instance_variable_get(:@view)
hall=w.send(:create,0,:keep,0)
guard=w.send(:create,0,:guard,0)
remote=w.send(:create,0,:cannon_tower,1)
cannon=w.send(:create,0,:cannon_tower,0)
worker=w.instance_variable_get(:@entities)[seat.roster.find { |r| r[1]==:worker }.first]
worker.plot=guard.plot
guard.hp-=5
view.directory_select([hall.id])
choice=[:attach_tower,guard.id,[hall.id]]
assert(view.actions.include?(choice),[view.selection,view.actions,seat.roster].inspect)
assert_equal(:selection,seat.order(:attach_tower,[hall.id],remote.id))
assert_equal(:selection,seat.order(:attach_tower,[hall.id],worker.id))
before=seat.summary.values_at(:gold,:wood)
assert_equal(:ok,view.execute(choice))
assert_equal(before.map { |n| n-2 },seat.summary.values_at(:gold,:wood))
assert_equal(:unavailable,seat.order(:attach_tower,[hall.id],cannon.id))
assert_equal(:transport,seat.order(:embark,[worker.id],guard.id))
assert_equal([0,0,0,1],seat.automation_flags(hall.id)[4])
119.times { w.step }
assert_equal(:ok,seat.order(:train_once,[hall.id],:worker))
assert(seat.roster.any? { |r| r.first==guard.id },'Premature finish')
w.step
assert(!seat.roster.any? { |r| r.first==guard.id },'Source survived')
assert_equal([1,0,nil,nil],seat.automation_flags(hall.id)[4])
assert_equal(4,view.post_capacity(view.selection.first))
assert_equal(w.send(:maximum_health,hall)-5,hall.hp)
assert_equal(w.send(:maximum_health,hall),view.maximum_health(view.selection.first))
assert_equal(1,w.instance_variable_get(:@events).first.count { |x| x[1]==:tower_attached })
assert(!w.instance_variable_get(:@passengers).key?(hall.id),'Unexpected riders')
worker.plot=cannon.plot
extra=w.send(:lent_unit,0,:worker,0)
extra.plot=cannon.plot
assert_equal(:ok,seat.order(:attach_tower,[hall.id],cannon.id))
80.times { w.step }
assert_equal(8,view.post_capacity(view.selection.first))
assert_equal([1,1,nil,nil],seat.automation_flags(hall.id)[4])
assert_equal(2,w.instance_variable_get(:@mounted)[hall.id].size)
enemy=w.send(:create,1,:wall,0)
enemy.plot=hall.plot
enemy.plot+=2020
enemy.hp=2000
10.times {w.step}
assert(w.instance_variable_get(:@mounted)[hall.id].all? { |gun| gun.attack_at.positive? },'Both towers should fire')
assert(enemy.hp<2000,'Mounted weapons did not hit')
cat=w.send(:lent_unit,0,:catapult,0)
cat.plot=hall.plot
assert_equal(:ok,seat.order(:embark,[cat.id],hall.id))
8.times {w.step}
assert_equal(hall.id,cat.aboard)
assert_equal(4,w.send(:room_in,hall))
assert_equal(:ok,seat.order(:unload,[hall.id],0))
assert_equal(nil,cat.aboard)
w.send(:kill,hall)
assert_equal({},w.instance_variable_get(:@mounted))
puts 'Attached towers, construction, independent weapons and posts passed.'

# A tower under construction must still be a physical target. Orders and
# garrisons become available immediately after cancellation.
castle=w.send(:create,0,:castle,0)
t=w.send(:create,0,:guard,0)
worker.plot=t.plot
assert_equal(:ok,seat.order(:attach_tower,[castle.id],t.id))
assert_equal(:ok,seat.order(:cancel_attachment,[castle.id],nil))
assert_equal(8,w.send(:room_in,t))
assert_equal(:ok,seat.order(:attach_tower,[castle.id],t.id))
w.send(:kill,t)
assert_equal(nil,seat.automation_flags(castle.id)[4])
assert_equal({},w.instance_variable_get(:@assemblies))
assert(!seat.roster.any? { |r| r[5]&.first==:attach_tower },'Worker remained assigned to a lost tower')
# March under incoming fire ignores an undefended mill, never an armed tower.
u=w.send(:lent_unit,0,:infantry,0)
m=w.send(:create,1,:mill,0)
g=w.send(:create,1,:guard,0)
u.order=[:move,1]
u.engaged_id=m.id
u.engaged_until=w.tick+5
u.incoming_until=w.tick+4
assert(!w.send(:movement_waits_for_combat?,u,u.order),'March stalled at a mill')
assert(!w.send(:ignore_passive_building?,u,g),'March ignored an armed tower')
u.order=[:focus_fire,0,:mill,m.id]
assert(!w.send(:ignore_passive_building?,u,m),'Explicit focus was ignored')
