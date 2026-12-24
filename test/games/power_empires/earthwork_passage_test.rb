require_relative '../../../lib/power_empires/world'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
map=pe::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]])
w=pe::World.new(map:map,starts:[0,3],deposits:{})
earth=w.send(:create,0,:earthwork,1,exit_to:0,unfinished:true)
assert(map.passable?(0,1,0)); assert(map.passable?(0,1,1))
w.send(:commission,earth)
assert(map.next_step(0,1,:land,1),'An empty completed earthwork blocked the enemy')
worker=w.send(:lent_unit,0,:worker,0)
assert_equal(:ok,w.command(0,1,:embark,[worker.id],earth.id))
100.times { break if worker.aboard; w.step }
assert_equal(earth.id,worker.aboard)
assert(map.passable?(0,1,0),'Garrison blocked its own team')
assert(!map.next_step(0,1,:land,1),'Enemy route cache survived garrison arrival')
assert_equal(:ok,w.command(0,2,:unload,[earth.id],1))
assert(map.next_step(0,1,:land,1),'Leaving the earthwork did not reopen the passage')
w.send(:board_rider,earth,worker)
w.send(:kill,worker)
assert(map.passable?(0,1,1),'Loss of the last guard did not reopen the passage')
guard=w.send(:lent_unit,0,:worker,1)
w.send(:board_rider,earth,guard)
w.send(:convert_entity,earth,1)
assert(map.passable?(0,1,1)); assert(!map.passable?(0,1,0))
assert_equal(1,guard.seat)
# Upgrading an unoccupied earthwork closes the route only on wall completion.
w.send(:finish_transport,earth,:unload,1,nil)
assert(map.passable?(0,1,0))
w.instance_variable_get(:@upgrades)[earth.id]=[:wall,w.tick]
w.send(:advance_completed_upgrades)
assert_equal(:wall,earth.kind)
assert(!map.passable?(0,1,0)); assert(!map.passable?(0,1,1))
w.send(:kill,earth)
assert(map.passable?(0,1,0)); assert(map.passable?(0,1,1))
puts 'Earthworks: open passage, guarded team access, unloading, loss, capture, upgrade and route cache passed.'
