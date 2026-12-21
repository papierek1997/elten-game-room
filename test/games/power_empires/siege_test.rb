# frozen_string_literal: true
require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/scenarios'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

pe=GameRoomPowerEmpires
make=lambda do
  m=pe::OriginalBoard.new('jl4',rng:Random.new(1)).map
  w=pe::World.new(map:m,starts:[9,11],deposits:{},workers:1)
  castle=w.send(:create,0,:castle,1,plot:m.plots[1].last)
  a=w.send(:lent_unit,1,:catapult,2)
  a.plot=pe::Terrain.point(50,50) # C4, 15.05 m from B4's east meadow
  [w,castle,a]
end
w,castle,a=make.call
d=w.send(:lent_unit,1,:catapult,2)
d.plot=a.plot
match=pe::Match.new(w,%w[Owner Attacker])
target=[1,:castle,castle.id]
cmd={'n'=>1,'cmd'=>'siege','ids'=>[a.id,d.id],'target'=>target}
wire=JSON.parse(JSON.generate(cmd))
assert_equal([1,'ok'],match.receive('Attacker',wire))
assert_equal([1,'ok'],match.receive('Attacker',wire))
31.times { w.step }
assert_equal(1600,castle.hp)
assert(w.take_events(0).empty?)
w.step
assert_equal(1584,castle.hp)
80.times { w.step }
assert_equal(1504,castle.hp)
notes=JSON.parse(JSON.generate(match.query('Owner','alerts')))
remote=pe::RemoteSeat.new(Object.new)
remote.instance_variable_set(:@width,3)
remote.instance_variable_set(:@height,4)
remote.send(:apply,:alerts,nil,notes)
warning=[32,:siege_alert,1,[:castle,1,2],1,true]
assert_equal([warning],remote.take_notices,'One incoming alert per building and origin, no generic echo')
assert(match.query('Attacker','alerts')['notes'].none? { |r| r[1].to_s=='siege_alert' })
alerts=pe::Alerts.new
assert_equal(warning,alerts.ingest([warning],tick:32))
assert_equal(:first_attack,pe::SpeechPriority.category(warning))
%i[all combat alerts].each do |channel|
  alerts.select_channel(channel)
  assert_equal(warning,alerts.browse(-1))
end
alerts.select_channel(:economy)
assert(!alerts.any?)
assert_equal(:ok,w.command(1,2,:move,[a.id],1))
assert_equal(:ok,w.command(1,3,:stop,[d.id]))
assert_equal(:ok,w.command(1,4,:move,[a.id],1))
before=a.plot
15.times { w.step }
assert_equal(before,a.plot)
w.step
assert(a.plot!=before,'The move should start when packing ends')
assert_equal(1504,castle.hp)

# A different origin, a different building or a fresh incident warrants a new alarm.
w,castle,a=make.call
target=[1,:castle,castle.id]
assert_equal(:ok,w.command(1,1,:siege,[a.id],target))
32.times { w.step }
assert_equal(:siege_alert,w.take_events(0).first[1])
w.command(1,2,:stop,[a.id])
16.times { w.step }
assert_equal(:ok,w.command(1,3,:siege,[a.id],target))
32.times { w.step }
assert_equal([[80,:siege_alert,1,[:castle,1,2],1]],w.take_events(0))
w.send(:convert_entity,castle,1)
w.step
assert_equal(nil,a.order,'The captured castle must not remain a target')

# Ordinary attacks retain their range and alarm. Invalid actions cannot replace orders.
w,castle,a=make.call
a.plot=pe::Terrain.point(25,0)
target=[1,:castle,castle.id]
assert_equal(:ok,w.command(1,1,:focus_fire,[a.id],target))
w.step
assert_equal(:attack,w.take_events(0).first[1])
worker=w.send(:lent_unit,1,:worker,2)
assert_equal(:selection,w.command(1,2,:siege,[a.id,worker.id],target))
assert_equal(:no_target,w.command(1,3,:siege,[a.id],[1,:castle]))
assert_equal(:no_target,w.command(1,4,:siege,[a.id],[1,:farm,castle.id]))
assert_equal(:no_target,w.command(1,5,:siege,[a.id],[2,:worker,worker.id]))
assert_equal(:focus_fire,a.order.first)
assert_equal(:ok,w.command(1,6,:siege,[a.id],target))
assert_equal(0,w.roster(1).find { |r| r[0]==a.id }[5][4])
200.times { w.step; break if castle.hp<1592 }
assert_equal(1584,castle.hp)
assert_equal(:siege_alert,w.take_events(0).first[1])
assert_equal(:ok,w.command(1,7,:stop,[a.id]))
assert_equal([:packing_siege],w.roster(1).find { |r| r[0]==a.id }[5])
16.times { w.step }
assert_equal(nil,w.roster(1).find { |r| r[0]==a.id }[5])

# Even with team vision, a short distance across two sector borders
# allows only an approach, never a shot from the starting sector.
w,_,a=make.call
b=w.send(:create,0,:castle,4,plot:w.map.plots[4].last)
w.send(:reposition,a,10)
a.plot=pe::Terrain.point(0,-40)
assert_equal(:no_target,w.command(1,1,:siege,[a.id],[4,:castle,b.id]))
w.send(:lent_unit,1,:worker,7)
assert_equal(:ok,w.command(1,2,:siege,[a.id],[4,:castle,b.id]))
assert(a.order[4]!=10)
250.times do
  w.step
  assert_equal(1600,b.hp) if a.sector==10
  break if b.hp<1600
end
assert(b.hp<1600)
# Two sectors launching volleys against one building produce two distinct
# origins. A salvo must never choose a nearby soldier instead of its building.
map=pe::Terrain.new(5,1,types:[:plain]*5,passages:(0..3).map { |i| [i,i+1] },sector_width:20)
w=pe::World.new(map:map,starts:[0,4],deposits:{},opening_ticks:64)
castle=w.send(:create,0,:castle,2)
castle.plot=pe::Terrain::CENTER
units=[1,3].map { |s| w.send(:lent_unit,1,:catapult,s) }
infantry=w.send(:lent_unit,0,:infantry,1)
infantry.plot=pe::Terrain::CENTER
infantry.order=[:hold]
target=[2,:castle,castle.id]
assert_equal(:ok,w.command(1,1,:siege,units.map(&:id),target))
units.each do |u|
  sector,point=u.order[4,2]
  assert_equal(u.sector,sector)
  x,y=point.divmod(101)
  assert_equal(80**2,((sector-2)*100+x-50)**2+(y-50)**2)
  u.plot=point
end
63.times { w.step }
assert_equal(1600,castle.hp)
assert(w.take_events(0).empty?)
34.times { w.step }
assert_equal(1600-3*16,castle.hp)
assert_equal([1,3],w.take_events(0).select { |row| row[1]==:siege_alert }.map { |row| row[3].last }.sort)
assert_equal(pe::World::TROOPS[:infantry].first,infantry.hp)
assert_equal(:ok,w.command(1,2,:siege,units.map(&:id),target))
assert(units.all? { |u| u.order[6]<w.tick })
ship=w.send(:lent_unit,1,:air_transport,1)
ship.plot=units.first.plot
assert_equal(:ok,w.command(1,3,:embark,[units.first.id],ship.id))
15.times { w.step }
assert_equal(nil,units.first.aboard)
w.step
assert_equal(ship.id,units.first.aboard)
assert_equal(:selection,w.command(1,4,:siege,[units.first.id],target))

puts 'Siege: setup, range, authority, grouping, remote alerts, changes of orders, visibility and packing passed.'
