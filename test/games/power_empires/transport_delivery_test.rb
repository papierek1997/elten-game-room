# frozen_string_literal: true
require_relative '../../../lib/power_empires/mission_journal'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/controls'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
fixture=->(kind) do
  map=r::Terrain.new(6,2,types:[:plain]*6+[:sea]*6,passages:(0...5).map { |s| [s,s+1] })
  w=r::World.new(map:map,starts:[0,5],deposits:{},seed:11,public_seats:1)
  ship=w.send(:lent_unit,0,kind,kind==:boat ? 6 : 0)
  ship.plot=r::Terrain.point(20,-15)
  riders=2.times.map { w.send(:lent_unit,0,:archer,0) }
  riders.each { |u| w.send(:board_rider,ship,u) }
  [w,ship,riders]
end
finish=->(w,ship) do
  2000.times { break unless ship.order; w.step }
  assert_equal(nil,ship.order,'Delivery never completed')
end
%i[air_transport boat].each do |kind|
  w,ship,riders=fixture.call(kind)
  start=[ship.sector,ship.plot]
  seat=r::Seat.new(w,0)
  w.send(:sight_spell,0,3,2000)
  c=r::Controls.new(seat); c.directory_select([ship.id]); c.goto(3)
  assert(c.actions.include?([:deliver,3,[ship.id]]),'A remote shore omitted the delivery order')
  assert(c.actions.include?([:unload_here,nil,[ship.id]]),'Immediate disembarkation depends on the map cursor')
  assert_equal(:ok,seat.order(:deliver,[ship.id],3))
  finish.call(w,ship)
  assert_equal(start,[ship.sector,ship.plot],'Return did not reach the exact origin')
  assert(riders.all? { |u| u.sector==3 && !u.aboard },'Passengers did not reach the destination')
  200.times { w.step }
  assert_equal(start,[ship.sector,ship.plot],'Delivery repeated itself')

  # One landing place remains. Unlanded cargo returns, with one explanation.
  w,ship,riders=fixture.call(kind)
  143.times { w.send(:lent_unit,0,:worker,3) }
  start=[ship.sector,ship.plot]
  seat=r::Seat.new(w,0)
  assert_equal(:ok,seat.order(:deliver,[ship.id],3))
  finish.call(w,ship)
  assert_equal(1,riders.count { |u| u.aboard==ship.id },'The remaining passenger was lost or forced ashore')
  assert_equal(1,riders.count { |u| !u.aboard && u.sector==3 })
  assert_equal(start,[ship.sector,ship.plot])
  assert_equal(1,w.take_events(0).count { |row| row[1]==:unload_blocked })
end

w,ship,riders=fixture.call(:air_transport)
seat=r::Seat.new(w,0)
assert_equal(:ok,seat.order(:deliver,[ship.id],3))
4.times { w.step }
assert_equal(:ok,seat.order(:unload_here,[ship.id]))
assert_equal(:unload,ship.order.first)
4.times { w.step }
assert_equal(nil,ship.order,'Immediate unloading left an automatic return queued')
assert(riders.none?(&:aboard),'Immediate unloading did not unload at the vehicle')
assert_equal(:transport,seat.order(:deliver,[seat.roster.find { |v| v[1]==:hall }.first],3))
assert_equal(:invalid,seat.order(:unload_here,[ship.id],3))

# A successful delivery can be replayed while still outbound or returning.
w,ship,riders=fixture.call(:boat)
journal=r::MissionJournal.new(w,'delivery-test',11)
assert_equal(:ok,journal.controller.order(:deliver,[ship.id],3))
70.times { w.step }
copy,other,=fixture.call(:boat)
replay=r::MissionJournal.new(copy,'delivery-test',11)
replay.load(JSON.parse(JSON.generate(journal.snapshot)))
1000.times { break if replay.advance(budget:3) }
assert(!replay.loading?,'Delivery replay did not finish')
assert_equal(w.roster(0),copy.roster(0))
finish.call(w,ship); finish.call(copy,other)
assert_equal(w.roster(0),copy.roster(0))

# The wire rejects internal return orders and treats delivery as an owned order.
w,ship,=fixture.call(:boat)
w.instance_variable_set(:@public_seats,2)
wire=r::Match.new(w,%w[A B])
assert_equal('invalid',wire.receive('A',{'cmd'=>'return_delivery','ids'=>[ship.id],'n'=>100,'target'=>0})[1])
assert_equal('selection',wire.receive('B',{'cmd'=>'deliver','ids'=>[ship.id],'n'=>1,'target'=>0})[1])
puts 'Transport delivery: air/water round trips, partial landing, one return, cancellation, ownership and replay passed.'
