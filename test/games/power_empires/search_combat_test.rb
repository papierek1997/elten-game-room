# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
setup=-> do
  r::World.new(map:r::Terrain.new(6,1,types:[:plain]*6,passages:(0...5).map { |i| [i,i+1] },sector_width:24),
    starts:[0,5],deposits:{},workers:1,seed:9,objective:->(*) {nil})
end
w=setup.call
front=w.send(:lent_unit,0,:rider,0)
rear=w.send(:lent_unit,0,:archer,0)
rear.plot=30*101+50; front.plot=70*101+50
foe=w.send(:lent_unit,1,:worker,2); foe.order=[:hold]; foe.hp=5
r::Seat.new(w,0).order(:search,[front.id,rear.id])
rest_start=nil; rest_end=nil; violations=0
1200.times do
  w.step
  op=w.instance_variable_get(:@searches).values.first
  break unless op
  if op[:phase]==:march && op[:direction]==[1,0]
    fx=front.sector*100+front.plot/101; rx=rear.sector*100+rear.plot/101
    violations+=1 if rx>fx+2
  end
  rest_start||=w.tick if op[:phase]==:rest
  if rest_start && op[:phase]==:march
    rest_end=w.tick; break
  end
end
assert_equal(0,violations,'Archer overtook its melee cover')
assert(rest_start && rest_end,'No completed fight and regrouping phase')
assert(rest_end-rest_start>=32,'Victory pause was shorter than eight game seconds')
assert(!w.instance_variable_get(:@entities).key?(foe.id))

w=setup.call
front=w.send(:lent_unit,0,:infantry,0); bow=w.send(:lent_unit,0,:archer,0)
# A strong but stationary defence is observed before the group crosses into it.
8.times { u=w.send(:create,1,:guard,2);u.plot=90*101+50 }
r::Seat.new(w,0).order(:search,[front.id,bow.id])
furthest=0; retreat=false; rested=false
1200.times do
  w.step
  furthest=[furthest,front.sector,bow.sector].max
  op=w.instance_variable_get(:@searches).values.first
  retreat||=op && op[:phase]==:retreat
  rested||=retreat && op && op[:phase]==:rest
end
assert(furthest<2,'Group charged overwhelming visible defences')
assert(!rested,'Retreat added the victory pause')
assert(w.take_events(0).any? { |e| e[1]==:search_blocked },'No safe route was left without explanation')
assert(front.hp.positive? && bow.hp.positive?)
puts 'Search combat: shielded march, victory regroup, known strength assessment and safe blocked-route handling.'
