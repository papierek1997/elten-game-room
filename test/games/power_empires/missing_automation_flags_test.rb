# frozen_string_literal: true
require_relative '../../../lib/power_empires/controls'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

# A remote seat has no automation flags for a unit whose roster mode was
# missing or rejected. The order menu must still open for that selection.
map=GameRoomPowerEmpires::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]])
w=GameRoomPowerEmpires::World.new(map:map,starts:[0,3],deposits:{0=>[12,20]},garrisons:[{worker:2,infantry:2},{infantry:2}])
seat=GameRoomPowerEmpires::Seat.new(w,0)
def seat.automation_flags(_id) = nil
controls=GameRoomPowerEmpires::Controls.new(seat)
controls.select(:forces)
orders=controls.actions.map(&:first)
assert(orders.include?(:repeat_search),'Repeat search missing without automation flags')
assert(orders.include?(:move),'Move missing without automation flags')
puts 'Order menu opens for units without automation flags.'
