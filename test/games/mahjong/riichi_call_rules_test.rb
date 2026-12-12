require_relative '../../support/assertions'
require_relative '../../../games/mahjong_support/table_round'
require_relative '../../../games/mahjong_support/private_flow'
include GameRoomTest::Assertions

def call_round(variant, wall: [96, 97])
  hands = [[16] + (80..92).to_a, [4, 8, 12, 20, 24] + (40..47).to_a,
           [17, 18, 19] + (52..61).to_a, (64..76).to_a]
  flow = GameRoomMahjong::TileFlow.new(hands: hands, wall: wall, seat: 0, phase: :discard)
  GameRoomMahjong::TableRound.new(flow: flow, variant: variant, dealer: 0).action(seat: 0, type: :discard, tile: 16, generation: 0)
end

def resolve_call(round, claimant, choice)
  round.window.pending.each do |seat|
    round = round.action(seat: seat, type: :claim, choice: seat == claimant ? choice : [:pass], generation: round.flow.generation)
  end
  round
end

round = resolve_call(call_round('riichi'), 2, [:pung, 4])
assert_equal([4], round.blocked_discards)
assert(round.flow.hands[2].include?(19))
assert(!round.legal_discards.include?(19))
assert_raises(ArgumentError) { round.action(seat: 2, type: :discard, tile: 19, generation: round.flow.generation) }
allowed = round.legal_discards.first
next_round = round.action(seat: 2, type: :discard, tile: allowed, generation: round.flow.generation)
assert_equal([], next_round.blocked_discards)

chow = resolve_call(call_round('riichi'), 1, [:chow, 2])
assert_equal([4, 1], chow.blocked_discards)
assert(chow.flow.hands[1].include?(4))
assert(!chow.legal_discards.include?(4), 'The other end of the called sequence must not be discarded immediately')
assert_raises(ArgumentError) { chow.action(seat: 1, type: :discard, tile: 4, generation: chow.flow.generation) }
hk = resolve_call(call_round('hong_kong'), 2, [:pung, 4])
assert_equal([], hk.blocked_discards)
assert(hk.legal_discards.include?(19), 'Riichi swap-call restrictions must not leak into the HK profile')
furiten_call = call_round('riichi').with(furiten: [false, true, true, false])
after_call = resolve_call(furiten_call, 2, [:pung, 4])
assert_equal([false, true, false, false], after_call.furiten,
  'Only the player making their own call leaves temporary furiten')
assert_equal([false, true, true, false], furiten_call.furiten)

# Three exposed sets, then 2344m on a 1m discard: 123m would leave
# only 44m, both forbidden by the swap-call restriction.
def short_call(variant, last, private_view: false)
  hands = [[0] + (80..92).to_a, [4, 8, 12, last], (52..64).to_a, (65..77).to_a]
  open_sets = [9, 10, 11].map do |k|
    {type: :pung, first_kind: k, tiles: [4*k, 4*k+1, 4*k+2], from: 0}
  end
  flow = private_view ? GameRoomMahjong::PrivateTileFlow : GameRoomMahjong::TileFlow
  model = private_view ? GameRoomMahjong::PrivateTableRound : GameRoomMahjong::TableRound
  table = flow.new(hands: hands, melds: [[], open_sets, [], []], wall: [96, 97], seat: 0, phase: :discard)
  model.new(flow: table, variant: variant, dealer: 0).action(seat: 0, type: :discard, tile: 0, generation: 0)
end

[false, true].each do |private_view|
  blocked = short_call('riichi', 13, private_view: private_view)
  assert(!blocked.window.offers[1].include?([:chow, 0]), 'A chow without a legal discard was offered')
  assert_raises(ArgumentError) { resolve_call(blocked, 1, [:chow, 0]) }
  assert(!blocked.refresh_claims.window.offers[1].include?([:chow, 0])) if private_view
  legal = short_call('riichi', 16, private_view: private_view)
  assert_equal([16], resolve_call(legal, 1, [:chow, 0]).legal_discards)
  hk = short_call('hong_kong', 13, private_view: private_view)
  assert_equal([12, 13], resolve_call(hk, 1, [:chow, 0]).legal_discards)
end
partial = short_call('riichi', 'hidden:draw:0', private_view: true)
assert(partial.refresh_claims.window.offers[1].include?([:chow, 0]), 'Unknown tiles are not proof of an illegal call')

last = call_round('riichi', wall: [])
assert(last.window.offers.values.flatten(1).all? { |choice| %i[pass win].include?(choice.first) }, 'The final discard only permits passing or a win')
assert_raises(ArgumentError) { last.action(seat: 2, type: :claim, choice: [:pung, 4], generation: last.flow.generation) }
puts 'PASS Riichi call rules: immediate same/opposite discard forbidden, legal choices preserved, HK unchanged and final-discard set calls blocked'
