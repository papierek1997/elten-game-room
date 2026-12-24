require_relative '../../../lib/power_empires/world'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires

%i[earthwork wall massive_wall gate massive_gate].each do |kind|
  [0,1].each do |side|
    map=pe::Terrain.new(3,1,types:[:plain]*3,passages:[[0,1],[1,2]])
    w=pe::World.new(map:map,starts:[0,2],deposits:{},garrisons:[{},{}])
    barrier=w.send(:create,1,kind,1,exit_to:0)
    w.send(:board_rider,barrier,w.send(:lent_unit,1,:worker,1)) if kind==:earthwork
    attacker=w.send(:lent_unit,0,:infantry,side)
    before=barrier.hp
    assert_equal(:ok,w.command(0,1,:focus_fire,[attacker.id],[1,kind,barrier.id]),"Cannot order attack on #{kind} from #{side}")
    240.times { w.step }
    assert(barrier.hp<before,"No damage to #{kind} from #{side}")
    assert_equal(side,attacker.sector,'Attacking must not let infantry walk through the barrier')
    assert(!map.passable?(0,1,0),'Attack accidentally opened the passage')
  end
end

# A wall can be hit from the other bank of its own passage, not through an
# unrelated closed passage into another building or infantry behind the wall.
map=pe::Terrain.new(3,1,types:[:plain]*3,passages:[[0,1],[1,2]])
w=pe::World.new(map:map,starts:[0,2],deposits:{},garrisons:[{},{}])
barrier=w.send(:create,1,:wall,1,exit_to:0)
attacker=w.send(:lent_unit,0,:infantry,0)
defender=w.send(:lent_unit,1,:infantry,1)
attacker.plot=pe::Terrain.point(49,0)
defender.plot=barrier.plot
assert_equal(:route,w.command(0,1,:focus_fire,[attacker.id],[1,:infantry,defender.id]))
assert_equal(:no_target,w.command(0,2,:focus_fire,[attacker.id],[1,:wall,attacker.id]))
100.times { w.step }
assert_equal(pe::World::TROOPS[:infantry].first,defender.hp,'Infantry hit an unrelated unit through the wall')
puts 'Fortifications: attacks from both faces, blocked crossing and unrelated-target protection passed.'
