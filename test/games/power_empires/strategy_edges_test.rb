# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
setup=-> do
  w=r::World.new(map:r::Terrain.new(7,1,types:[:plain]*7,passages:(0...6).map { |i| [i,i+1] },sector_width:24),
    starts:[0,3,6],deposits:{},workers:1,seed:4,objective:->(*) {nil})
  w.instance_variable_get(:@known)[0][:conversion]=true
  w
end
w=setup.call
target=w.send(:lent_unit,1,:rider,2); target.plot=70*101+50; target.order=[:hold]
priest=w.send(:lent_unit,0,:priest,2); priest.plot=20*101+50; priest.mana=200
seat=r::Seat.new(w,0)
2.times do
  assert_equal(:ok,seat.order(:cast,[priest.id],[:conversion,2,:rider,target.id]))
  seat.order(:stop,[priest.id]); priest.mana=200; priest.spell_at=0
end
assert_equal(2,w.take_events(1).count { |e| e[1]==:conversion_attempt },'Repeated attempts were suppressed')
seat.order(:cast,[priest.id],[:conversion,2,:rider,target.id])
31.times { w.step }
assert_equal(1,target.seat)
w.step
assert_equal(0,target.seat)
assert(!w.send(:conversion_protected?,target,2,nil),'Unrelated enemies got a grace period')

w=setup.call
building=w.send(:create,1,:farm,2); building.plot=70*101+50
priest=w.send(:lent_unit,0,:priest,2); priest.plot=20*101+50; priest.mana=200
seat=r::Seat.new(w,0)
seat.order(:cast,[priest.id],[:conversion,2,:farm,building.id])
79.times { w.step }; assert_equal(1,building.seat)
w.step; assert_equal(0,building.seat)

w=setup.call
building=w.send(:create,1,:farm,2); building.plot=70*101+50
soldier=w.send(:lent_unit,1,:infantry,2); soldier.plot=65*101+50
r::Seat.new(w,1).order(:resign,[])
priest=w.send(:lent_unit,0,:priest,2); priest.plot=20*101+50; priest.mana=200
seat=r::Seat.new(w,0)
seat.order(:cast,[priest.id],[:conversion,2,:farm,building.id])
39.times { w.step }; assert(w.abandoned?(building))
w.step; assert_equal(0,building.seat)
assert(!w.abandoned?(building))
priest.mana=200; priest.spell_at=0
seat.order(:cast,[priest.id],[:conversion,2,:infantry,soldier.id])
24.times { w.step }; assert_equal(0,soldier.seat)
1200.times { w.step }
assert(w.instance_variable_get(:@entities).key?(soldier.id),'Captured soldier still deserted')
assert(w.instance_variable_get(:@standing)[0][:farm].positive?)

w=setup.call
neutral=w.send(:lent_unit,1,:archer,2); neutral.plot=70*101+50
own=w.send(:lent_unit,0,:archer,2); own.plot=60*101+50; own.order=[:hold]
r::Seat.new(w,1).order(:resign,[])
before=[neutral.hp,own.hp]
20.times { w.step }; assert_equal(before,[neutral.hp,own.hp],'Armies attacked abandoned troops without provocation')
r::Seat.new(w,0).order(:focus_fire,[own.id],[2,:archer,neutral.id])
20.times { w.step }
assert(own.hp<before[1],'Abandoned troops never defended themselves')

# The receiving client understands every new event and the new activity.
%i[conversion_attempt conversion_started conversion_interrupted search_contact search_complete search_blocked converting].each do |kind|
  assert_equal(kind,r::RemoteSeat::SYMBOLS[kind.to_s])
end
puts 'Strategy edges: repeated alarms, timed buildings, recovery from abandonment, defensive neutrality and guest vocabulary.'
