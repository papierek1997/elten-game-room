# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/controls'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires

# Air transport: a crew of two workers and a guard shuttles gold from a field
# without a town hall. Out, dig, home and drop repeat; the guard rides along.
make=->(types,deposits) do
  pe::World.new(map:pe::Terrain.new(types.size,1,types:types,passages:(0...types.size-1).map { |i| [i,i+1] }),
    starts:[0,types.size-1],deposits:deposits,workers:1,seed:4,objective:->(*) {nil})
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
puts 'Resource shuttle: air and sea cycles, guards, no storage bonus and cancellation.'
