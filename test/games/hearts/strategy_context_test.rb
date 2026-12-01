require_relative '../../support/dealt_card_games'
include GameRoomTest::Assertions

table = GameRoomTest::DealtCardTable.new('hearts', count: 4, seed: 317)
table.play_strategy while table.state[:phase] != :playing
12.times { table.play_strategy }
game, replay, actor = table.game, table.replay, table.replay.current_player
view = game.send(:hearts_bot_view, replay, actor)
assert_equal(table.state[:play_count], view[:played].size, 'Public current-deal play chronology is incomplete')
assert_equal(13 - view[:played].count { |seat, _| seat == view[:seat] }, view[:hand].size)
before = Marshal.dump(view)
choice = GameRoomGames::HeartsBot::Position.new(view).choose(game.send(:legal_cards, replay.state, actor).map { |card| GameRoomGames::HeartsCards.decode(card) })
assert_equal(before, Marshal.dump(view), 'Hearts forecast changed its observation')
assert(game.send(:legal_cards, replay.state, actor).include?(GameRoomGames::HeartsCards.encode(choice)))

poisoned = Marshal.load(Marshal.dump(replay))
poisoned.state[:hands].each_key { |player| poisoned.state[:hands][player] = ['hidden'] * poisoned.state[:hands][player].size if player != actor }
assert_equal(view, game.send(:hearts_bot_view, poisoned, actor), 'Actual foreign hands enter the planner')

rules, bot = GameRoomGames::HeartsRules, GameRoomGames::HeartsBot
captured = [[], [[:spades, 12]], [], []]
cards = [[:hearts, 10], [:hearts, 14]]
assert_equal([:hearts, 14], bot.play(cards, [[:hearts, 12], [:hearts, 2], [:hearts, 3]],
  captured: captured, seat: 0, owners: [1, 2, 3]), 'Bot did not interrupt the sole remaining moon candidate')
assert_equal(3, bot.pass(rules::DECK.first(13)).uniq.size)
assert_equal([:hearts, 2], bot.play([[:hearts, 2], [:hearts, 14]], [[:hearts, 12]],
  captured: [[[:spades, 12]], [], [], []], seat: 0, hand: [[:hearts, 2], [:hearts, 14]], owners: [1]),
  'Merely taking the queen does not justify chasing every remaining penalty')
puts 'PASS Hearts current-deal observations, legal bounded forecast, moon defence and hidden-hand isolation'

# The final three opposing cards are unknown. Both choices below have
# forced continuations in every distribution consistent with public play.
# Only the exposed plays, our cards, our pass and the scoreboard are inputs.
def late_choice(seat, hand, scores, limit, passed, chronology)
  cards = GameRoomGames::HeartsCards
  plays = chronology.split.map { |move| [Integer(move[0]), cards.decode(move[1..])] }
  captured = Array.new(4) { [] }
  plays.each_slice(4) do |trick|
    next unless trick.size == 4
    pile = trick.map(&:last)
    owner = trick.fetch(GameRoomGames::HeartsRules.trick_winner(pile)).first
    captured[owner].concat(pile)
  end
  legal = hand.map { |card| cards.decode(card) }
  public_view = {seat:seat, hand:legal, scores:scores, limit:limit, played:plays, trick:plays.last(3),
    captured:captured, broken:true, passed:{1=>passed.map { |card| cards.decode(card) }}}
  cards.encode(GameRoomGames::HeartsBot::Position.new(public_view).choose(legal))
end
winning = '12C 29C 35C 0JC 0JS 16S 2AS 34S 2QS 33S 07S 15S 2AD 35D 0QD 1KD 2TC 3AC 0QC 17C 38S 09D 1TS 2KS 24C 38C 0KH 1KC 13C 24H 39S 07D 16C 29H 35H 0TH 16H 2JH 3AH 03H 37H 08H 12H 26D 08D 1TD 23D'
avoiding = '32C 05C 19C 2QC 2KD 37D 05D 1JD 22S 37S 05S 14S 36S 0TS 1JS 28S 16C 24C 33S 08C 08D 12D 2AD 3QD 23C 34H 0AC 1JC 0KC 1TC 2AH 34D 0TH 13H 26H 38H 0AS 17C 2JH 3KS 09S 19D 2TD 3QS 3QH 05H 19H'
assert_equal('QH', late_choice(3,%w[QH 2S],[5,39,6,2],45,%w[KC TS 4D],winning),
  'Both choices leave us on 6. Only QH ends the match with our win')
assert_equal('KH', late_choice(2,%w[2H KH],[4,0,15,7],23,%w[TC 9H 9D],avoiding),
  'Taking a penalty to keep playing is better than handing Bob a certain match win')
puts 'PASS Hearts late decisions: force a match win or avoid an immediate match loss'
