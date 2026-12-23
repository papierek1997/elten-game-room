# encoding: UTF-8
# frozen_string_literal: true
require_relative '../../support/background_help_native'
require EltenTestHost.file('src/ui/controls/grid_box.rb')
Object.send(:remove_const,:GridBox) if defined?(GridBox) && GridBox!=EltenAPI::Controls::GridBox
GridBox=EltenAPI::Controls::GridBox unless defined?(GridBox)
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/scenarios'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires

# A screen reader user cannot see a carrier fill up or fly away. Every leg
# of a transport journey must be part of the unit's spoken line.
world=pe::World.new(**pe::Scenarios.skirmish(:crossroads,2))
seat=pe::Seat.new(world,0)
field=pe::Playfield.new(seat,announce:->(_){},objective:-> {''},choose:->(*_){nil},confirm:->(_){false})
home=world.roster(0).first[2]
ship=world.send(:lent_unit,0,:air_transport,home)
men=3.times.map { world.send(:lent_unit,0,:infantry,home) }
far=world.map.adjacent(world.map.adjacent(home).first).find { |s| s!=home }
lines=Hash.new { |h,k| h[k]=[] }
record=-> { [ship,men.first].each { |u| r=seat.roster.find { |x| x[0]==u.id }; lines[u.id] << field.send(:unit_line,r) if r } }
assert_equal(:ok,seat.order(:embark,men.map(&:id),ship.id))
world.step; record.call
assert(lines[ship.id].last.end_with?('Waiting for passengers'),'Carrier waiting for passengers is silent')
assert(lines[men.first.id].last.end_with?('Boarding: Air transport 1'),'Boarding passenger is silent')
40.times { world.step; record.call }
assert(lines[ship.id].last.end_with?('Passengers: 3'),'Loaded carrier does not count its passengers')
assert(lines[men.first.id].last.end_with?('On board: Air transport 1'),'Passenger does not say where it rides')
assert_equal(:ok,seat.order(:deliver,[ship.id],far))
world.step; record.call
place=field.grid.coordinate_label(far%seat.width,far/seat.width)
assert(lines[ship.id].last.end_with?("Delivering to #{place}, then returning. Passengers: 3"),"Delivery leg: #{lines[ship.id].last}")
200.times { world.step; record.call; break if ship.order&.first==:return_delivery }
assert(lines[ship.id].last.include?('Returning to'),'Return leg is silent')
row=seat.roster.find { |x| x[0]==ship.id }
{out:'Resource shuttle: taking the crew to',dig:'Resource shuttle: waiting for loads at',
 home:'Resource shuttle: carrying loads to the store',drop:'Resource shuttle: waiting for the crew at the store'}.each do |phase,text|
  assert(field.send(:transport_activity,row,[:shuttle,far,0,phase]).start_with?(text),"Silent shuttle leg #{phase}")
end
assert_equal("Resource shuttle: gold at #{place}",field.send(:action_label,[:shuttle,[far,0],[ship.id]]))
puts 'Transport states: waiting, boarding, on board, passengers, delivery and return are spoken.'
