# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/controls'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

pe=GameRoomPowerEmpires
map=pe::Terrain.new(4,2,types:[:plain]*4+[:sea]*4,passages:[[0,1],[1,2],[2,3]])
world=pe::World.new(map:map,starts:[0,3],deposits:{},workers:1,gold:500,wood:500)
world.send(:create,0,:shipyard,0)
ships=2.times.map { world.send(:lent_unit,0,:destroyer,4).id }
world.send(:share_tech,0,:hull)
reinforced=world.send(:lent_unit,0,:destroyer,4).id
seat=pe::Seat.new(world,0)
controls=pe::Controls.new(seat);controls.goto(4)
controls.directory_select(ships+[reinforced])
choice=[:refit,:hull,ships]
assert(controls.actions.include?(choice),'Only the two unequipped destroyers should receive the group refit')
assert_equal(:ok,controls.execute(choice))
ships.each { |id| assert_equal(:hull,seat.fleet_status(id)[:refit].first) }
assert_equal(nil,seat.fleet_status(reinforced)[:refit])
assert_equal(:unavailable,controls.execute(choice),'An outdated menu must not start another refit')
cancel=[:cancel_refit,nil,ships]
assert(controls.actions.include?(cancel))
assert_equal(:ok,controls.execute(cancel))
assert(ships.all? { |id| seat.fleet_status(id)[:refit].nil? })
puts 'Grouped fleet refit and cancellation affect only eligible ships.'
