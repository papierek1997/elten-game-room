require_relative '../../support/assertions'
require_relative '../../../games/belote_support/belote_bot'
include GameRoomTest::Assertions
bot = GameRoomGames::BeloteBot
trick = [[:clubs, 10], [:clubs, 7], [:clubs, 14]]
cards = [[:diamonds, 14], [:diamonds, 7], [:hearts, 11]]
assert_equal([:diamonds, 14], bot.play(cards, :hearts, trick: trick, partner_winning: true),
  'Bot overtook a winning partner instead of contributing a valuable discard')
assert_equal([:clubs, 14], bot.play([[:clubs, 14], [:clubs, 7]], :hearts,
  trick: [[:clubs, 10], [:clubs, 8], [:clubs, 9]]), 'Bot gave away a trick it could win')
assert_equal([:clubs, 13], bot.play([[:clubs, 12], [:clubs, 13]], :hearts,
  trick: [[:clubs, 7], [:clubs, 8], [:clubs, 9]]), 'Bot retained a higher card when every legal card won')
tops = [[:hearts, 11], [:hearts, 9]]
# J and 9 are two certain winners worth 34. Attack can still have the
# 20-point declaration: 162 - 34 + 20 = 148, and equality is not a defeat.
assert(bot.certain_defeat?(tops, :hearts, 150), 'Passed a certain double')
assert(!bot.certain_defeat?(tops, :hearts, 148), 'Doubled a contract still reachable exactly')
assert(!bot.certain_defeat?(tops, :spades, 160), 'Counted non-trumps as certain')
assert(!bot.certain_defeat?([[:hearts, 9]], :hearts, 160), 'Nine is not safe with jack outstanding')
assert(bot.certain_defeat?(tops + [[:hearts, 12]], :hearts, 130), 'Counted the opponents’ impossible meld')
assert(!bot.certain_defeat?(tops, :hearts, 130), 'Ignored the opponents’ possible meld')
top_seven = [11,9,14,10,13,12,8].map { |rank| [:spades,rank] }
# With seven certain tricks the enemy can collect at most three aces,
# a ten, and the last trick: 53. Do not count our optional marriage.
assert(bot.certain_contract?(top_seven, :spades, 109))
assert(!bot.certain_contract?(top_seven, :spades, 110))
assert(!bot.certain_contract?(top_seven - [[:spades,11]], :spades, 80))
assert(bot.certain_contract?(top_seven + [[:spades,7]], :spades, 160))
puts 'PASS Belote strategy: feed partner, win an available trick, shed high cards in a forced win'
