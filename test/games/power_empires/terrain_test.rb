require_relative '../../../lib/power_empires/terrain'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
t = GameRoomPowerEmpires::Terrain.new(3, 3, types: [:plain, :river, :plain, :plain, :bridge, :plain, :plain, :river, :mountain],
  passages: [[0,3], [3,4], [4,5], [5,2], [3,6]])
assert_equal(3, t.next_step(0, 2, :land))
assert_equal(1, t.next_step(0, 2, :air))
assert_equal(nil, t.next_step(0, 8, :land))
assert_equal(4, t.next_step(1, 7, :water)) # Ships pass below the same bridge where troops cross.
assert_equal(nil, t.next_step(1, 6, :water))
assert_equal(nil, t.next_step(-1, 2, :land))
assert(t.flow(2, :land).equal?(t.flow(2, :land)), 'Requests from multiple soldiers must reuse the tree')
wide = GameRoomPowerEmpires::Terrain.new(64, 64, types: Array.new(4096,:plain), passages: [])
assert_equal(1, wide.next_step(0, 63, :air))
assert_equal(nil, wide.next_step(0, 63, :land))
begin
  GameRoomPowerEmpires::Terrain.new(3, 2, types: Array.new(6,:plain), passages: [[2,3]])
  raise 'Row wrap accepted as a passage'
rescue ArgumentError
end
puts 'Power Empires: sector navigation, obstacles, movement media and shared routing passed.'
