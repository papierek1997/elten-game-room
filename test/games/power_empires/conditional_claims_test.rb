# frozen_string_literal: true
require_relative '../../../lib/power_empires/project_board'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
m=pe::MapProject.build(name:'Race',width:7,height:3,players:3)
[14,20,0].each_with_index { |s,i| m.start_here(i+1,s,true) }
m.cells[10]['army']=[[0,'massive_gate',1,100,3],[0,'massive_gate',1,100,17],[0,'archer',15,90]]
m.cells[6]['army'] << [0,'farm',1,100]
m.change { m.post_units(10,m.cells[10]['army'][0],1,:archer,4,90,source:m.cells[10]['army'][2]) }
build=->(mode,value,s=10) do
  m.claim_on_entry(0,s,mode,value)
  w=m.preview
  w.instance_variable_set(:@opening_ticks,500)
  w
end
army=->(w,seat) { w.instance_variable_get(:@owned)[seat].values }
arrive=->(w,seat,s=10) do
  u=army.call(w,seat).find { |v| v.kind==:worker }
  w.send(:reposition,u,s)
  u
end
w=build.call('troops_percent',50)
assert_equal([[10,1,'troops_percent',50,0,8]],w.available_claims)
arrive.call(w,1)
w.step
arrive.call(w,0)
w.step
victims=army.call(w,3).select { |u| u.kind==:archer && !u.aboard }
w.send(:convert_entity,victims.shift,2)
w.send(:kill,army.call(w,2).last,killer:1)
6.times { |i| w.send(:kill,victims.shift,killer:i%2) }
w.step
assert_equal([7,8],w.available_claims.first.last(2))
w.send(:kill,victims.shift,killer:2)
w.step
assert_equal([],w.available_claims)
assert_equal({archer:7,massive_gate:2,farm:1},w.unit_acquisitions(1)[:converted])
assert_equal({},w.unit_acquisitions(0)[:converted])
assert_equal(1,w.take_events(1).count { |a| a[1]==:army_claimed })
assert_equal([],army.call(w,3))

# The original entrant has left. A player already on the point gets the
# award, even if a different player scored the final kill at a distance.
w=build.call('troops_count',1)
pioneer=arrive.call(w,0)
w.step
arrive.call(w,1)
w.step
w.send(:reposition,pioneer,9)
w.send(:kill,army.call(w,3).find { |u| u.kind==:archer && !u.aboard },killer:2)
w.step
assert_equal(14,w.unit_acquisitions(1)[:converted][:archer])
assert_equal([],w.available_claims)

# Troops inside the destroyed building survive and are still claimable.
w=build.call('buildings_percent',50)
assert_equal([0,2],w.available_claims.first.last(2))
gates=army.call(w,3).select { |u| u.kind==:massive_gate }
gates.each { |u| w.send(:kill,u,killer:0) }
w.step
assert_equal([2,2],w.available_claims.first.last(2))
arrive.call(w,2)
w.step
assert_equal({archer:15,farm:1},w.unit_acquisitions(2)[:converted])
w=build.call('buildings_count',1)
arrive.call(w,1)
farm=army.call(w,3).find { |u| u.kind==:farm }
w.send(:convert_entity,farm,0)
w.step
assert_equal([0,1],w.available_claims.first.last(2))
w.send(:kill,farm,killer:2)
w.step
assert_equal(15,w.unit_acquisitions(1)[:converted][:archer])

# The selected gate is bound by identity, not by type, array index or plot.
key=m.mark_claim_target(10,m.cells[10]['army'][1],1)
m.claim_on_entry(0,9,'building',key)
copy=pe::MapProject.new(JSON.parse(JSON.generate(m.data)))
copy.cells[10]['army'].reverse!
w=copy.preview
w.instance_variable_set(:@opening_ticks,500)
arrive.call(w,1,9)
barriers=w.instance_variable_get(:@barriers)
w.send(:kill,barriers.fetch([3,10]),killer:1)
w.step
assert_equal([0,1],w.available_claims.first.last(2))
chosen=barriers.fetch([10,17])
w.send(:convert_entity,chosen,0)
w.step
assert_equal([0,1],w.available_claims.first.last(2))
w.send(:kill,chosen,killer:2)
w.step
assert_equal(15,w.unit_acquisitions(1)[:converted][:archer])
copy.change { copy.cells[10]['army'].delete_if { |row| row.dig(5,'key')==key } }
assert(copy.issues.include?([:claim_target,9,0]))
assert_raises(pe::MapProject::Invalid) { copy.preview }
assert(copy.restore)
assert_equal([],copy.issues)
copy.change { copy.cells[10]['army'].find { |r| r.dig(5,'key')==key }[0]=1 }
assert(copy.issues.include?([:claim_target,9,0]))

# Contesting and leaving reset the continuous hold clock. Wall clock speed
# changes only how many simulation ticks are run per second.
w=build.call('hold',2)
pioneer=arrive.call(w,0)
8.times { w.step }
assert_equal(1,w.available_claims.size)
rival=arrive.call(w,1)
12.times { w.step }
assert_equal(0,w.available_claims.first[4])
w.send(:reposition,rival,11)
5.times { w.step }
w.send(:reposition,pioneer,9)
arrive.call(w,1)
8.times { w.step }
assert_equal(1,w.available_claims.size)
w.step
assert_equal(15,w.unit_acquisitions(1)[:converted][:archer])

# A gate grants bow users one level like a lookout. Both the actual
# firing solution and objective scoring use the archer's platform.
%i[gate massive_gate].each do |kind|
  g=pe::MapProject.build(name:'Gate',width:3,height:1)
  g.start_here(1,0,true)
  g.start_here(2,2,true)
  g.cells[1]['army']=[[0,kind.to_s,1,100,2],[0,'archer',1,100],[0,'infantry',1,100]]
  g.post_units(1,g.cells[1]['army'].first,1,:archer,1,100)
  g.post_units(1,g.cells[1]['army'].first,1,:infantry,1,100)
  w=g.preview
  fort=army.call(w,2).find { |v| v.kind==kind }
  target=arrive.call(w,0,1)
  fort.plot=5*101+50
  target.plot=45*101+50
  troops=army.call(w,2).reject { |v| v==fort }
  troops.each { |v| v.plot=fort.plot }
  near=[[1,0,0,w.send(:sector_targets,w.team_for(2),2,1,true,nil)]]
  troops.each do |v|
    platform=v.aboard ? fort : v
    archer_on_gate=v.aboard && v.kind==:archer
    assert_equal(archer_on_gate ? 1 : 0,w.send(:search_force_row,v,platform).last)
    victim,_=w.send(:firing_solution,v,platform,w.send(:active_weapon,v),near,{})
    assert_equal(archer_on_gate ? target.id : nil,victim&.id)
  end
end

# Against the same targets, the same archer at full health has the
# same strength on either side. Garrisoned archers matter, as do injuries.
p=pe::MapProject.build(name:'Strength',width:5,height:1)
p.start_here(1,0,true)
p.start_here(2,4,true)
p.cells[2]['army']=[[0,'watchpost',1,100],[0,'archer',2,100]]
p.post_units(2,p.cells[2]['army'].first,1,:archer,1,nil,source:p.cells[2]['army'].last)
p.cells[0]['army'] << [1,'archer',3,100]
p.claim_on_entry(0,2,'power',150)
w=p.preview
attackers=army.call(w,0).select { |u| u.kind==:archer }
attackers.first(2).each { |u| w.send(:reposition,u,2) }
w.step
assert_equal(1,w.available_claims.size)
w.send(:reposition,attackers.last,2)
attackers.last.hp*=0.5
w.step
assert_equal(1,w.available_claims.size)
attackers.last.hp*=2
w.step
# 3 against 2 only meets 150% once the lookout loses its elevation.
assert_equal(1,w.available_claims.size)
tower=army.call(w,2).find { |v| v.kind==:watchpost }
defender=army.call(w,2).find(&:aboard)
high=w.send(:search_force_row,defender,tower)
low=w.send(:search_force_row,attackers.first)
assert(w.send(:search_power,[high],[low])>w.send(:search_power,[low],[high]))
w.send(:kill,tower,killer:1)
w.step
assert_equal([],w.available_claims)
assert_equal({archer:2},w.unit_acquisitions(0)[:converted])
p.cells[2]['high']=true
w=p.preview
a=army.call(w,0).find { |u| u.kind==:archer }
b=army.call(w,2).find { |u| u.kind==:archer && !u.aboard }
flat=w.send(:search_force_row,a)
hill=w.send(:search_force_row,b)
score=->(from,to) { w.send(:search_power,[from],[to]) }
assert_equal(score.call(flat,flat),score.call(hill,hill))
assert_equal(score.call(flat,flat)*0.5,score.call(flat,hill))
assert(score.call(hill,flat)>score.call(flat,flat))
assert_equal(score.call(hill,flat)+score.call(flat,flat),w.send(:search_power,[hill,flat],[flat]))
p.change { p.claim_on_entry(0,2,'troops_count',3) }
assert(p.issues.include?([:claim_count,2,0]))
[['hold',0],['troops_percent',101],['buildings_count',-1],['power',50],['building',nil],['other',1]].each do |mode,value|
  assert_raises(pe::MapProject::Invalid) { p.change { p.claim_on_entry(0,2,mode,value) } }
end
puts 'Shared thresholds, distinct gates, early arrivals, hold resets, combat advantage and validation passed.'
