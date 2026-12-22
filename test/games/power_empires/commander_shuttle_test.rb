# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires

# The home island has timber but no gold; known gold lies on another island.
# The commander shuttles workers there with its idle air transport instead
# of building a town hall on the far island.
types=%i[plain plain ocean ocean plain ocean plain]
w=pe::World.new(map:pe::Terrain.new(7,1,types:types,passages:[[0,1]]),starts:[0,6],
  deposits:{1=>[0,200],4=>[300,0]},workers:4,seed:4,objective:->(*) {nil})
seat=pe::Seat.new(w,0)
ship=w.send(:lent_unit,0,:air_transport,4)
bot=pe::Commander.new(seat,difficulty: :normal)
shuttled=false
3000.times { bot.update; w.step; shuttled ||= ship.order&.first==:shuttle }
assert(shuttled,'Commander never shuttled to the gold island')
assert(w.instance_variable_get(:@stock)[4][0]<300,'No gold was mined on the far island')
assert(w.roster(0).none? { |u| %i[hall great_hall].include?(u[1]) && u[2]==4 },'Commander built a hall instead of shuttling')
assert(bot.instance_variable_get(:@detector_ids).to_h.empty? || !bot.instance_variable_get(:@detector_ids).key?(ship.id),'Shuttle vehicle was sent detecting')
puts 'Commander shuttle: workers mine a gold island without a town hall.'
