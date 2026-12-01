require_relative '../../support/dealt_card_games'
include GameRoomTest::Assertions
round = GameRoomGames::BeloteRules
hand = [[:hearts, 9], [:hearts, 11], [:diamonds, 14]]
raise unless round.legal(hand, [[:clubs, 7], [:hearts, 9]], trump: :hearts, partner_winning: false) == [[:hearts, 11]]
raise unless round.legal(hand, [[:clubs, 7]], trump: :hearts, partner_winning: true) == hand
raise unless round.legal(hand, [[:hearts, 9]], trump: :hearts, partner_winning: true) == [[:hearts, 11]]
table = GameRoomTest::DealtCardTable.new('belote', count: 4, seed: 17)
actor = table.replay.current_player
bid = table.game.legal_actions(table.replay, actor).find { |action| action['choice'] != 'pass' }
assert_equal(:ok, table.act(actor, bid))
table.finish_production_round
assert_equal(32, table.state[:play_count])
assert_equal(162, table.state[:trick_points].values.sum)
assert_equal(:round_complete, table.state[:phase])

meld_table = GameRoomTest::DealtCardTable.new('belote', count: 4, seed: 1, options: {'variant'=>'coinchee'})
while meld_table.state[:phase] == :bidding
  person = meld_table.replay.current_player
  choice = meld_table.state[:contract] ? 'pass' : '80:spades'
  action = meld_table.game.legal_actions(meld_table.replay, person).find { |a| a['choice'] == choice }
  assert_equal(:ok, meld_table.act(person, action))
end
while meld_table.state[:phase] == :playing
  view = meld_table.replay
  person = view.current_player
  options = meld_table.game.legal_actions(view, person)
  action = GameRoomBots.choose(meld_table.game.bot_strategy, {actions: options, actor: person, game: meld_table.game,
    replay: view, random_source: GameRoomRandom::SeededSource.new(1 + meld_table.state[:play_count])})
  if action['choice_id'] == 'meld'
    plain = options.find { |a| a['card'] == action['card'] && !a.key?('choice_id') }
    assert(plain, 'Offering a bot a declaration removed the human’s ordinary play')
    assert_equal('play', meld_table.game.action_for(plain, view, person)[1].events.first.action)
  end
  assert_equal(:ok, meld_table.act(person, action))
end
assert_equal(2, meld_table.events.count { |e| e['action'] == 'belote_play_meld' })
assert_equal(20, meld_table.state[:bonuses].values.sum)
puts 'PASS production Belote: legal trumps, a real auction and all eight tricks'
