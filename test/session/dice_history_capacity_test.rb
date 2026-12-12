require_relative '../support/session_runner'
require_relative '../../games/balut'
require_relative '../../games/kosciane'
require_relative '../../games/blackjack_dice'
require_relative '../../games/farkle'

[GameRoomGames::Balut.new, GameRoomGames::Kosciane.new].each do |game|
  assert(!game.session_history_capacity(game.default_options), "Changed unrelated #{game.id} budget")
end
[
  [GameRoomGames::Yahtzee.new, {'matches'=>10}, 8 * 10 * 16 * 4],
  [GameRoomGames::Yahtzee.new, {'matches'=>10, 'extra_categories'=>false}, 8 * 10 * 13 * 4],
  [GameRoomGames::Yahtzee.new, {'matches'=>8}, 8 * 8 * 16 * 4],
  [GameRoomGames::BlackjackDice.new, {'variant'=>'one_die', 'scoring'=>'chips', 'round_limit'=>100}, (1 + 8 * 5) * 100],
  [GameRoomGames::BlackjackDice.new, {'score_limit'=>100}, 8 * 100 * 6],
  [GameRoomGames::Farkle.new, {'score_limit'=>10000}, 8 * 200 * 3],
  [GameRoomGames::Farkle.new, {'turn_minimum'=>0, 'entry_minimum'=>0}, 8 * 200 * 3]
].each do |game, settings, required|
  assert(!game.session_history_capacity(game.default_options), "#{game.id}: small table changed")
  options = game.new_game_options(game.table_creation_options(settings))
  assert(!game.options_error(options, player_count: 8), "Invalid fixture: #{game.id}")
  limit = game.session_history_capacity(options) || GameRoomLiveSessionStore::STACK_ENTRIES
  assert(limit > required && limit <= 32_768, "#{game.id}: #{limit} cannot hold #{required} actions plus start")
  restored = game.options_from_json(JSON.generate(options))
  assert(game.session_history_capacity(restored) == limit, 'Restoring lost the extended history budget')
end
puts 'PASS long dice game budgets including saved options and short-table defaults'
