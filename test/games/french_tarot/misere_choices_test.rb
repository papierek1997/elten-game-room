require_relative '../../support/french_tarot'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

game = GameRoomGames::FrenchTarotTable.new
env = GameRoomTest::PrivateSimulation.new_game(game: game, players: %w[A B C D], seed: 1, options: {'tarot_misere'=>true})
choices = {}
100.times do
  view = env.replay
  state = view.state
  break if env.finished?
  actions = env.legal_actions
  if state[:phase] == :playing && [11, 13, 39].include?(state[:play_count])
    assert(state[:tarot_misere])
    assert_equal(state[:play_count] == 13 ? 1 : 3, state[:trick].length)
    chosen = game.bot_strategy.choose(actions: actions, actor: env.active_actor, game: game, replay: view,
      context: env.context, random_source: Random.new(2))
    choices[state[:play_count]] = chosen.fetch('card')
  end
  move = state[:phase] == :bidding ? actions.find { |entry| entry['choice'] == 'pass' } : actions.first
  assert_equal(:ok, env.step(move))
end
assert(env.finished?, 'The reference deal did not finish')
assert_equal([11,13,39], choices.keys)
assert(%w[13X 6X 7X 15X 18X].include?(choices[11]), "Donated four penalty points to self with #{choices[11]}")
assert(%w[TD JD AD QD].include?(choices[13]), "Paid four points before the last seat despite a safe discard: #{choices[13]}")
assert(%w[4X 10X 11X].include?(choices[39]), "Took an avoidable four extra points with #{choices[39]}")
puts 'PASS Misère: safe discards in intermediate and last seats; no unnecessary Fool or Petit penalty'
