require_relative '../../../games/reversi'
require_relative '../../../lib/game_simulation'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

# From the default opening, a losing bot has the only remaining move.
# Passing skips the opponent, returning to the exact same position.
game = GameRoomGames::Reversi.new
env = GameRoomSimulation::Environment.new_game(game: game, players: %w[Alice Bob], options: game.default_options)
prefix = '3,2 4,2 5,1 2,3 1,4 4,1 5,0 2,5 2,4 2,1 4,5 0,3 0,5 2,2 1,3 5,4 1,5 0,4 6,3 6,4 0,2 1,6 3,5 5,2 1,1 2,6 3,7 2,7 5,3 1,2 3,6 0,1 5,5 6,2 0,6 6,0 0,0 6,5 6,6 4,0 7,1 6,7 3,0 5,6 7,6 3,1 5,7 4,7 7,7 4,6 7,0 7,5 2,0 7,2 7,3 6,1 1,7 0,7 7,4'
prefix.split.each do |coordinates|
  x, y = coordinates.split(',').map(&:to_i)
  assert_equal(:ok, env.step({'kind'=>'grid','action'=>'select','x'=>x,'y'=>y}))
end
actor = env.active_actor
pass = env.legal_actions.find { |move| move['action'] == 'pass' }
assert(pass, 'Voluntary passing must remain available to people')
before = game.bot_search_key(env.replay, actor)
assert_equal(:ok, env.step(pass))
assert_equal(before, game.bot_search_key(env.replay, actor))
assert_equal(actor, env.active_actor)
move = game.bot_strategy.choose(actions: env.legal_actions, actor: actor, random_source: env.random_source,
  game: game, replay: env.replay, simulation: env)
assert_equal('select', move['action'], 'Bot chose a pass that leads straight back to itself')
assert_equal(:ok, env.step(move))
assert(env.finished?, 'Bot did not finish the game')
assert_equal(-1.0, env.reward(actor))
# Two consecutive voluntary passes can also return the board to the same
# bot when both sides have placements. Do not edit the cached action array.
env = GameRoomSimulation::Environment.new_game(game: game, players: %w[Alice Bob], options: game.default_options)
assert(!game.bot_pass_stalls?(env.replay, env.active_actor), 'Opening pass still changes the turn')
2.times { assert_equal(:ok, env.step(pass)) }
assert(game.bot_pass_stalls?(env.replay, env.active_actor), 'Two-sided pass cycle went unnoticed')
actions = env.legal_actions
move = game.bot_strategy.choose(actions: actions, actor: env.active_actor, random_source: env.random_source,
  game: game, replay: env.replay)
assert_equal('select', move['action'])
assert(actions.include?(pass), 'Bot filtered the shared action list in place')
puts 'PASS Reversi: no voluntary self-loop by a losing bot, human passing unaffected'
