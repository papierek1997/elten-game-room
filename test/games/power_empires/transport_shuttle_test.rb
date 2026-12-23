# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/controls'
require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires

# Air transport: a crew of two workers and a guard shuttles gold from a field
# without a town hall. Out, dig, home and drop repeat; the guard rides along.
# These deposits have been seen; order_rules_test covers hidden ones.
make=->(types,deposits) do
  world=pe::World.new(map:pe::Terrain.new(types.size,1,types:types,passages:(0...types.size-1).map { |i| [i,i+1] }),
    starts:[0,types.size-1],deposits:deposits,workers:1,seed:4,objective:->(*) {nil})
  deposits.each_key { |s| world.instance_variable_get(:@charted_deposits)[0][s]=true }
  world
end
w=make.([:plain]*6,{3=>[120,0]})
seat=pe::Seat.new(w,0)
ship=w.send(:lent_unit,0,:air_transport,0)
workers=2.times.map { w.send(:lent_unit,0,:worker,0) }
guard=w.send(:lent_unit,0,:infantry,0)
crew=workers+[guard]
assert_equal(:ok,seat.order(:embark,crew.map(&:id),ship.id))
30.times { w.step }
assert(crew.all? { |u| u.aboard==ship.id },'Crew did not board')
assert_equal(:deposit,seat.order(:shuttle,[ship.id],[4,0]),'A field without gold accepted a shuttle')
bank=w.instance_variable_get(:@economies)[0]
gold=bank.gold
assert_equal(:ok,seat.order(:shuttle,[ship.id],[3,0]))
phases=[]
800.times do
  w.step
  phase=ship.order&.[](3)
  phases << phase if phases.last!=phase
end
assert_equal(%i[out dig home drop out dig home drop],phases.first(8),'Shuttle legs out of order')
mined=120-w.instance_variable_get(:@stock)[3][0]
assert(bank.gold-gold>=4,'Shuttled gold did not reach the store')
assert(bank.gold-gold<=mined,'Shuttle created gold')
assert(guard.aboard==ship.id || guard.sector==ship.sector,'Guard was left behind')

# A shuttled load is carried from another field: no storage bonus.
w2=make.([:plain]*6,{3=>[120,0]})
w2.send(:create,0,:mill,0)
worker=w2.send(:lent_unit,0,:worker,0)
worker.cargo=[0,1,:shuttle]
worker.order=[:gather,3,0]
before=w2.instance_variable_get(:@economies)[0].gold
40.times { w2.step; break unless worker.cargo }
assert_equal(before+1,w2.instance_variable_get(:@economies)[0].gold,'A shuttled load earned a storage bonus')

# Any new order to the vehicle ends the cycle and releases the crew.
assert_equal(:ok,seat.order(:stop,[ship.id]))
assert_equal(nil,w.instance_variable_get(:@shuttle_crew)&.fetch(ship.id,nil),'Stopped shuttle kept its crew')

# Boats land the crew on the deposit's shore and on the store's shore.
w=make.(%i[plain ocean ocean plain],{3=>[60,0]})
seat=pe::Seat.new(w,0)
boat=w.send(:lent_unit,0,:boat,1)
crew=2.times.map { w.send(:lent_unit,0,:worker,0) }
assert_equal(:ok,seat.order(:embark,crew.map(&:id),boat.id))
40.times { w.step }
assert(crew.all? { |u| u.aboard==boat.id },'Crew did not board the boat')
bank=w.instance_variable_get(:@economies)[0]
gold=bank.gold
assert_equal(:ok,seat.order(:shuttle,[boat.id],[3,0]))
1200.times { w.step }
assert(bank.gold>gold,'Boat shuttle brought no gold')
# The carrier's menu offers a shuttle for each resource of a visible deposit,
# only while workers are aboard.
w=make.([:plain]*6,{1=>[50,30]})
seat=pe::Seat.new(w,0)
ship=w.send(:lent_unit,0,:air_transport,0)
soldier=w.send(:lent_unit,0,:infantry,0)
assert_equal(:ok,seat.order(:embark,[soldier.id],ship.id)); 20.times { w.step }
c=pe::Controls.new(seat); c.directory_select([ship.id]); c.goto(1)
assert(c.actions.none? { |a| a[0]==:shuttle },'A carrier without workers offered a shuttle')
digger=w.send(:lent_unit,0,:worker,0)
assert_equal(:ok,seat.order(:embark,[digger.id],ship.id)); 20.times { w.step }
c=pe::Controls.new(seat); c.directory_select([ship.id]); c.goto(1)
assert(c.actions.include?([:shuttle,[1,0],[ship.id]]) && c.actions.include?([:shuttle,[1,1],[ship.id]]),'Missing gold or timber shuttle')
# A store inland of the landing: the boat keeps cycling, the crew walks back.
[1,2].each do |inland|
  types=[:plain]*inland+%i[plain ocean ocean plain plain]
  w=make.(types,{inland+3=>[60,0]})
  seat=pe::Seat.new(w,0)
  boat=w.send(:lent_unit,0,:boat,inland+1)
  worker=w.send(:lent_unit,0,:worker,inland)
  assert_equal(:ok,seat.order(:embark,[worker.id],boat.id)); 50.times { w.step }
  assert_equal(:ok,seat.order(:shuttle,[boat.id],[inland+3,0]))
  legs=[]
  1200.times { w.step; leg=boat.order&.[](3); legs<<leg if legs.last!=leg }
  assert(legs.count(:drop)>=3,"Store #{inland} inland: only #{legs.count(:drop)} deliveries")
end

# From felling to the store, for either order of creation: no timber bonus
# from the mill in the cycle, the usual one for ordinary gathering.
loaded=->(deposits,vehicle_first:true;w,ship,worker,seat) do
  w=make.([:plain]*6,deposits)
  w.send(:create,0,:mill,0)
  ship=w.send(:lent_unit,0,:air_transport,0) if vehicle_first
  worker=w.send(:lent_unit,0,:worker,0)
  ship||=w.send(:lent_unit,0,:air_transport,0)
  seat=pe::Seat.new(w,0)
  assert_equal(:ok,seat.order(:embark,[worker.id],ship.id)); 30.times { w.step }
  assert_equal(ship.id,worker.aboard)
  [w,seat,ship,worker]
end
income=->(w,material,limit=800;bank,read,before) do
  bank=w.instance_variable_get(:@economies)[0]
  read=->{ material.zero? ? bank.gold : bank.wood }
  before=read.call
  limit.times { w.step; break if read.call>before }
  read.call-before
end
[true,false].each do |first|
  [0,1].each do |material|
    w,seat,ship,_=loaded.({3=>[120,120]},vehicle_first:first)
    assert_equal(:ok,seat.order(:shuttle,[ship.id],[3,material]))
    earned=income.(w,material)
    assert(earned.positive?)
    assert_equal(120-w.instance_variable_get(:@stock)[3][material],earned,'A shuttled load gained or lost material')
  end
end
w=make.([:plain]*6,{1=>[0,120]})
w.send(:create,0,:mill,0)
worker=w.send(:lent_unit,0,:worker,1)
assert_equal(:ok,pe::Seat.new(w,0).order(:work,[worker.id],[1,1]))
earned=income.(w,1)
assert(earned>120-w.instance_variable_get(:@stock)[1][1],'Ordinary gathering lost its storage bonus')

# Interruptions. No accepted order, loss or missing store leaves a vehicle
# waiting for a crew that will not come, or a stale crew list.
digging=->(;w,seat,ship,worker) do
  w,seat,ship,worker=loaded.({3=>[120,120]})
  assert_equal(:ok,seat.order(:shuttle,[ship.id],[3,0]))
  250.times { w.step; break if ship.order&.[](3)==:dig && !worker.aboard }
  assert_equal(:dig,ship.order[3])
  [w,seat,ship,worker]
end
free=->(w,ship) do
  assert(ship.order&.first!=:shuttle,'The vehicle is still shuttling')
  assert(w.instance_variable_get(:@shuttle_of).empty? && w.instance_variable_get(:@shuttle_crew).empty?,'Stale shuttle crew')
end
w,seat,ship,worker=digging.()
assert_equal(:ok,seat.order(:stop,[worker.id])); 2.times { w.step }
free.(w,ship)
assert_equal(nil,worker.order)
w,seat,ship,_=digging.()
w.send(:kill,ship)
assert(w.instance_variable_get(:@shuttle_of).empty? && w.instance_variable_get(:@shuttle_crew).empty?,'A lost vehicle kept its crew')
w,seat,ship,_=digging.()
other=w.send(:lent_unit,0,:infantry,3)
assert_equal(:ok,seat.order(:embark,[other.id],ship.id))
free.(w,ship)
# A refused order leaves the running cycle alone.
w,seat,ship,_=digging.()
assert_equal(:transport,seat.order(:unload,[ship.id],3))
assert_equal(:shuttle,ship.order&.first)
%i[unload unload_here].each do |action|
  w,seat,ship,worker=loaded.({3=>[120,120]})
  assert_equal(:ok,seat.order(:shuttle,[ship.id],[3,0])); w.step
  assert_equal(:ok,seat.order(action,[ship.id],action==:unload ? ship.sector : nil))
  free.(w,ship)
  100.times { w.step }
  assert_equal(0,worker.sector,"#{action} left the old cycle running")
end
# The last store falls during delivery: one notice, load kept, vehicle free.
# With another store the same load goes there.
[false,true].each do |spare|
  w,seat,ship,worker=digging.()
  400.times { w.step; break if ship.order&.[](3)==:drop && !worker.aboard }
  assert(worker.cargo,'The worker has nothing to deliver')
  w.take_events(0)
  w.instance_variable_get(:@depots)[0].values.each { |v| w.send(:kill,v) }
  w.send(:create,0,:hall,2) if spare
  if spare
    earned=income.(w,0,1500)
    assert(earned.positive?,'The load was not taken to the remaining store')
  else
    300.times { w.step }
    free.(w,ship)
    assert(worker.cargo,'The undelivered load disappeared')
    assert_equal(1,w.take_events(0).count { |e| e.include?(:no_store) },'Missing store not reported exactly once')
    assert_equal(:ok,seat.order(:embark,[worker.id],ship.id)); 40.times { w.step }
    assert_equal(:store,seat.order(:shuttle,[ship.id],[3,0]))
    status=pe::RemoteSeat.const_get(:STATUS)
    assert_equal(:store,status['store'],'A guest hears a generic refusal')
  end
end
puts 'Resource shuttle: air and sea cycles, guards, no storage bonus and cancellation.'
