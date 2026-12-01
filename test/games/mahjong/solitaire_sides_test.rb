require_relative '../../support/assertions'
require_relative '../../../games/mahjong_support/solitaire'
include GameRoomTest::Assertions

position = GameRoomMahjong::Solitaire::Position
board = GameRoomMahjong::Solitaire.new(positions: [
  position.new(x: 0, y: 0, level: 0), position.new(x: 2, y: 0, level: 0),
  position.new(x: 4, y: 0, level: 0), position.new(x: 2, y: 0, level: 1)], tiles: [0, 1, 4, 5])
assert_equal([:left], board.open_sides(0))
assert_equal([:right], board.open_sides(2))
assert_equal([:left, :right], board.open_sides(3))
assert_equal(true, board.covered?(1))
assert_equal(false, board.free?(1))
assert_equal(true, board.free?(0))
flat = GameRoomMahjong::Solitaire.new(positions: [0, 1].flat_map { |row|
  [0, 1, 2].map { |column| position.new(x: column * 2, y: row * 2, level: 0) }
}, tiles: (0...6).to_a)
assert_equal([], flat.open_sides(1))
assert_equal(false, flat.covered?(1))
assert_equal(false, flat.free?(1))
solitaire = GameRoomMahjong::Solitaire
solitaire::LAYOUTS.each do |layout|
  first = solitaire.deal(seed: 25, layout: layout)
  next_deal = solitaire.deal(seed: 26, layout: layout)
  assert(first.game.positions.equal?(next_deal.game.positions), 'A fixed layout should reuse its immutable geometry across deals')
  assert(first.game.tiles != next_deal.game.tiles && first.game.tiles.frozen?, 'A new seed must still choose fresh faces')
  pair = first.solution.first
  moved = first.game.remove(*pair)
  restored = moved.restore_pair(*pair)
  [moved, restored].each do |game|
    assert(game.positions.equal?(first.game.positions) && game.tiles.equal?(first.game.tiles), 'Removing or undoing cannot rebuild the deal geometry or faces')
  end
  assert_equal([144, 142, 144], [first.game, moved, restored].map { |game| game.remaining.length })
  assert_equal(first.game.free_slots, restored.free_slots)
end
puts 'PASS Solitaire side status: left/right/both, side-blocked versus covered and original free-tile rules'
