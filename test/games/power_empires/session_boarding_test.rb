# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
map=r::Terrain.new(6,2,types:[:plain]*6+[:sea]*6,passages:(0...5).map { |s| [s,s+1] })
w=r::World.new(map:map,starts:[0,5],deposits:{},workers:1)
seat=r::Seat.new(w,0)
ship=w.send(:lent_unit,0,:air_transport,0)
ship.plot=r::Terrain.point(40,40)
riders=9.times.map { w.send(:lent_unit,0,:archer,0).tap { |u| u.plot=r::Terrain.point(-45,-45) } }
assert_equal(:ok,seat.order(:embark,riders.map(&:id),ship.id))
assert(riders.none?(&:aboard),'Boarding teleported distant soldiers')
assert_equal(8,w.instance_variable_get(:@boarding).fetch(ship.id).size)
assert_equal(1,w.take_events(0).count { |row| row[1]==:transport_full },'Full carrier was not explained once')
assert_equal(:ok,seat.order(:embark,[riders.first.id],ship.id),'Repeated embark duplicated a reservation')
assert(w.instance_variable_get(:@order_queues).empty?,'A passenger consumed the carrier order queue')
500.times { w.step; break if riders.count(&:aboard)==8 }
assert_equal(8,riders.count(&:aboard),'Reserved passengers did not physically arrive')
assert_equal(nil,ship.order,'Carrier continued waiting after everyone boarded')
assert(w.instance_variable_get(:@boarding).empty?)
assert_equal(:passengers,seat.order(:embark,[riders.last.id],ship.id))

# Retasking either side and killing a waiting passenger releases its space.
other=w.send(:lent_unit,0,:air_transport,0)
third=w.send(:lent_unit,0,:air_transport,0)
waiting=riders.last
assert_equal(:ok,seat.order(:embark,[waiting.id],other.id))
assert_equal(:ok,seat.order(:embark,[waiting.id],third.id))
assert(!w.instance_variable_get(:@boarding).key?(other.id),'Double reservation in two carriers')
assert_equal(:ok,seat.order(:stop,[third.id]))
assert_equal(nil,waiting.order)
assert(w.instance_variable_get(:@boarding).empty?)
assert_equal(:ok,seat.order(:embark,[waiting.id],other.id))
w.send(:kill,waiting,cancelled:true)
assert(w.instance_variable_get(:@boarding).empty?,'Dead passenger retained a berth')

# A two-post gate accepts only two, with one grouped refusal and real approach.
gate=w.send(:create,0,:gate,0,exit_to:1)
guard=3.times.map { w.send(:lent_unit,0,:infantry,0).tap { |u| u.plot=r::Terrain.point(-45,-45) } }
assert_equal(2,r::World::TRANSPORT[:gate]); assert_equal(4,r::World::TRANSPORT[:massive_gate])
assert_equal(:ok,seat.order(:embark,guard.map(&:id),gate.id))
refusals=w.take_events(0).select { |row| row[1]==:posts_full }
assert_equal(1,refusals.size)
assert_equal([:gate,gate.unit_number,true],refusals.first[3],'Partial entry sounded like a complete refusal')
500.times { w.step; break if guard.count(&:aboard)==2 }
assert_equal(2,guard.count(&:aboard))

# A boat and its passengers approach opposite sides of the same shore.
boat=w.send(:lent_unit,0,:boat,6);boat.plot=r::Terrain.point(0,40)
archer=w.send(:lent_unit,0,:archer,0);archer.plot=r::Terrain.point(0,-45)
assert_equal(:ok,seat.order(:load,[boat.id],archer.id))
assert_equal(nil,archer.aboard)
assert(w.instance_variable_get(:@sites)[0].key?(archer.id),'Waiting passenger disappeared from combat')
assert_equal(:shore,seat.order(:load_all,[boat.id],6))
assert_equal([:embark,boat.id],archer.order,'A rejected load cancelled the previous passenger')
500.times { w.step; break if archer.aboard }
assert_equal(boat.id,archer.aboard)
assert_equal(6,boat.sector)
assert_equal(0,archer.sector,'The passenger walked into the sea')

# Capturing either participant must not leave the former owner's reservation.
pending=w.send(:lent_unit,0,:archer,0)
pending.plot=r::Terrain.point(-45,-45)
assert_equal(:ok,seat.order(:embark,[pending.id],other.id))
w.send(:convert_entity,other,1)
assert_equal(nil,pending.order)
assert(w.instance_variable_get(:@boarding).empty?,'Captured carrier retained old reservations')
assert_equal(:ok,seat.order(:embark,[pending.id],third.id))
w.send(:convert_entity,pending,1)
assert(w.instance_variable_get(:@boarding).empty?,'Captured passenger retained its old berth')
puts 'Session boarding: physical approach, coast, reservations, duplicates, cancellation, death and garrison capacity passed.'
