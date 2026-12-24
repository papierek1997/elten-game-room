# frozen_string_literal: true
require_relative '../../../lib/power_empires/project_board'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/alerts'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

pe=GameRoomPowerEmpires
harbour=pe::MapProject.build(name:'Harbour',width:5,height:3,players:4,minimum:2)
[10,14,0,4].each_with_index { |s,i| harbour.start_here(i+1,s,true) }
harbour.data['neutrals']=3
harbour.cells[2]['army'] << [0,'worker',1,100]
harbour.set_terrain(5,'ocean')
harbour.set_terrain(6,'ocean')
harbour.cells[5]['army'] << [-2,'boat',1,70]
harbour.cells[6]['army'] << [-2,'destroyer',2,100]
before=JSON.generate(harbour.data)
harbour.change { harbour.claim_on_entry(-2,13) }
assert_equal([[-2,13]],harbour.entry_claims)
assert(harbour.restore)
assert_equal(before,JSON.generate(harbour.data))
assert(harbour.restore(true))
copy=pe::MapProject.new(JSON.parse(JSON.generate(harbour.data)))
assert_equal(harbour.data,copy.data)
[{},nil,[[1,13]],[[-3,13]],[[-1,15]],[[0,-1]],[[-1,1],[-1,2]],[[0,1,'bad']],[['0',1]]].each do |bad|
  assert_raises(pe::MapProject::Invalid) { copy.change { copy.data['entry_claims']=bad } }
  assert_equal(harbour.data,copy.data)
end
mission=pe::MapProject.build(name:'Solo',mission:true)
assert_raises(pe::MapProject::Invalid) { mission.change { mission.claim_on_entry(0,0) } }
copy.change { copy.claim_on_entry(-1,4) }
assert(copy.issues.include?([:empty_army,4,-1]))
assert_raises(pe::MapProject::Invalid) { copy.preview }
copy.restore

# One neutral owner is unused. Army 3 is the second actual neutral side
# after however many public seats were selected. Enter on foot to claim
# a fleet spread over two other sectors, preserving health and exact IDs.
[2,4].each do |count|
  w=copy.preview(count:count)
  assert_equal(count,w.seats)
  assert_equal([[13,3]],w.available_claims)
  ships=w.owned(count+1)
  other=w.owned(count)
  assert_equal(3,ships.size)
  assert_equal(1,other.size)
  assert_equal(1,w.unit_number(count+1,ships.first.first))
  origin=w.summary(1)
  weight=w.summary(count+1)[:in_use]
  saved_hp=ships.map { |id,*| w.instance_variable_get(:@entities).fetch(id).hp }
  seat=pe::Seat.new(w,1)
  w.survey(1,13)
  w.step
  assert_equal(ships,w.owned(count+1))
  assert_equal(:ok,seat.order(:move,[w.owned(1).find { |_,kind| kind==:worker }.first],13))
  80.times { w.step; break if w.owned(count+1).empty? }
  assert_equal([],w.available_claims)
  assert_equal([],w.owned(count+1))
  assert_equal(other,w.owned(count))
  assert_equal(ships,w.owned(1) & ships)
  assert_equal(saved_hp,ships.map { |id,*| w.instance_variable_get(:@entities).fetch(id).hp })
  assert_equal(origin[:in_use]+weight,w.summary(1)[:in_use])
  assert_equal(0,w.summary(count+1)[:in_use])
  assert_equal(:ok,seat.order(:move,[ships.first.first],6))
  assert_equal(:selection,w.command(0,1,:move,[ships.first.first],6))
  assert_equal({boat:1,destroyer:2},w.unit_acquisitions(1)[:converted])
  assert_equal({},w.unit_acquisitions(0)[:converted])
  notices=w.take_events(1).select { |e| e[1]==:army_claimed }
  assert_equal([[w.tick,:army_claimed,13,3,1]],notices)
  assert_equal([],w.take_events(0).select { |e| e[1]==:army_claimed })
  alerts=pe::Alerts.new
  assert_equal(notices.first,alerts.ingest(notices,tick:w.tick))
  assert_equal(notices.first,alerts.browse(-1))
  assert_equal(nil,w.outcome)
  runner=w.instance_variable_get(:@owned)[0].values.find { |u| u.kind==:worker }
  w.send(:reposition,runner,13)
  w.step
  assert_equal(ships,w.owned(1) & ships)
  assert_equal([],w.take_events(0).select { |e| e[1]==:army_claimed })
  assert_equal(harbour.data,copy.data)
end
# Starting on the objective, adding a building, looking at a sector or
# travelling as a neutral party does not count as a player's entry.
copy.claim_on_entry(-2,10)
w=copy.preview(count:2)
w.send(:create,0,:farm,10)
neutral=w.instance_variable_get(:@owned)[2].values.first
w.send(:reposition,neutral,10)
w.step
assert_equal(3,w.owned(3).size)
w.send(:reposition,w.instance_variable_get(:@owned)[0].values.first,11)
w.send(:reposition,w.instance_variable_get(:@owned)[0].values.first,10)
w.step
assert_equal(3,w.owned(3).size)
# Multiple arrivals within a tick. The result is independent of enumeration
# order and army size and cannot advance the combat random stream.
copy.claim_on_entry(-2,12)
winners=[[0,1],[1,0]].map do |order|
  w=copy.preview(count:2)
  shots=w.instance_variable_get(:@shot_random).dup
  order.each do |seat|
    units=w.instance_variable_get(:@owned)[seat].values.select { |u| u.kind==:worker }
    units.first(seat+1).each { |u| w.send(:reposition,u,12) }
  end
  w.step
  assert_equal(shots.rand,w.instance_variable_get(:@shot_random).rand)
  winners=[0,1].select { |i| w.owned(i).any? { |_,kind| kind==:boat } }
  assert_equal(1,winners.size)
  winners.first
end
assert_equal(winners.first,winners.last)

# At tick 1, two advances across edge 11/12 meet in sector 11. The
# soldier pushed back to his own sector cannot claim it by bouncing.
edge=pe::MapProject.new(JSON.parse(before))
edge.claim_on_entry(-2,11)
edge.cells[11]['army'] << [1,'infantry',1,100]
edge.cells[12]['army'] << [2,'infantry',1,100]
w=edge.preview(count:2)
a,b=[0,1].map { |i| w.instance_variable_get(:@owned)[i].values.find { |u| u.kind==:infantry } }
a.plot=pe::Terrain.point(50,0)
b.plot=pe::Terrain.point(-50,0)
assert_equal(:ok,w.command(0,1,:advance,[a.id],12))
assert_equal(:ok,w.command(1,1,:advance,[b.id],11))
w.step
assert_equal(11,a.sector)
assert_equal(11,b.sector)
assert_equal({boat:1,destroyer:2},w.unit_acquisitions(1)[:converted])

# Beach landing triggers the same entry rule as walking. The trigger
# can award several armies, without counting transfers as further entries.
landing=pe::MapProject.new(JSON.parse(before))
landing.set_terrain(7,'lake')
landing.cells[7]['army'] << [1,'boat',1,100]
landing.claim_on_entry(-2,12)
landing.claim_on_entry(0,12)
w=landing.preview(count:2)
crew=w.instance_variable_get(:@owned)[0].values
craft=crew.find { |u| u.kind==:boat }
w.send(:board_rider,craft,crew.find { |u| u.kind==:worker })
assert_equal(:ok,w.command(0,1,:unload,[craft.id],12))
100.times { w.step; break if craft.order.nil? }
assert_equal([1,3],w.take_events(0).filter_map { |e| e[3] if e[1]==:army_claimed }.sort)
assert_equal({worker:1,boat:1,destroyer:2},w.unit_acquisitions(0)[:converted])
assert_equal([],w.available_claims)

# When two independent objectives are on the same board, a gained unit
# standing on the other point must not trigger the second one.
landing.claim_on_entry(0,5)
w=landing.preview(count:2)
runner=w.instance_variable_get(:@owned)[0].values.find { |u| u.kind==:worker }
w.send(:reposition,runner,12)
2.times { w.step }
assert_equal([[5,1]],w.available_claims)
assert_equal(1,w.owned(2).size)

# Have the actual AI enter a cave for nearby resources without a manual
# order. The neutral army is not in the cave and is not the AI's target.
cave=pe::MapProject.build(name:'Cave',width:7,height:1)
cave.start_here(1,0,true)
cave.start_here(2,6,true)
cave.set_terrain(5,'cave')
cave.add_deposit(5,[0,100])
cave.add_deposit(5,[1,80])
cave.cells[6]['high']=true
cave.cells[3]['army'] << [0,'infantry',10,100]
cave.claim_on_entry(0,5)
%i[easy normal hard].each do |difficulty|
  w=cave.preview
  ai=pe::Commander.new(pe::Seat.new(w,1),difficulty:difficulty,seed:1)
  120.times { ai.update; w.step; break if w.available_claims.empty? }
  assert_equal({infantry:10},w.unit_acquisitions(1)[:converted])
  assert_equal([[w.tick,:army_claimed,5,1,1]],w.take_events(1).select { |e| e[1]==:army_claimed })
end

# A flyover counts as entry, but merely seeing the point does not.
# The same neutral army can own a port building and ships at sea.
port=pe::MapProject.new(JSON.parse(before))
port.cells[14]['army'] << [2,'air_transport',1,100]
port.cells[11]['army'] << [-2,'shipyard',1,75]
port.claim_on_entry(-2,13)
w=port.preview(count:2)
plane=w.owned(1).find { |_,kind| kind==:air_transport }.first
dock=w.owned(3).find { |_,kind| kind==:shipyard }.first
assert(w.visible?(1,13))
assert_equal([[13,3]],w.available_claims)
assert_equal(:ok,w.command(1,1,:move,[plane],13))
80.times { w.step;break if w.available_claims.empty? }
assert_equal({boat:1,destroyer:2,shipyard:1},w.unit_acquisitions(1)[:converted])
assert(w.factory(1,dock))
assert_equal(nil,w.factory(3,dock))
assert_equal([],w.owned(3))
assert_equal(0,w.instance_variable_get(:@scores)[1][2])
assert_equal(0,w.instance_variable_get(:@scores)[1][1])
assert_equal(0,w.instance_variable_get(:@scores)[1][0])

# A surrender creates a new, distinct non-playing side. Its aircraft and
# grown dragon must not lose their sight indices or rearm the map point.
island=pe::MapProject.new(JSON.parse(before))
island.cells[9]['army'] << [-2,'gunship',1,100] << [-2,'dragon',1,100]
island.cells[8]['army'] << [-2,'farm',6,100]
island.claim_on_entry(-2,13)
w=island.preview
owner=w.instance_variable_get(:@owned)
dragon=owner[5].values.find { |u| u.kind==:dragon }
[6,15].each do |mins|
  w.instance_variable_set(:@tick,mins*240)
  w.send(:advance_dragons)
end
assert_equal(2,dragon.dragon_stage)
w.send(:reposition,owner[1].values.last,13)
w.step
assert_equal(1,dragon.seat)
assert_equal(:ok,w.command(1,1,:resign,[]))
assert(w.abandoned?(dragon))
assert_equal(6,dragon.seat)
assert(w.visible?(dragon.seat,dragon.sector))
assert_equal([],w.available_claims)
w.step
assert_equal(nil,w.outcome)

plain=pe::MapProject.new(JSON.parse(before))
w=plain.preview(count:2)
w.send(:reposition,w.instance_variable_get(:@owned)[0].values.last,13)
w.step
assert_equal(3,w.owned(3).size)
assert_equal(nil,w.instance_variable_get(:@entry_claims))
puts 'Skirmish entry: stable army numbers, fleet, one winner, no false entries or effects on unconfigured maps passed.'
