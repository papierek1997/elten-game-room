require_relative '../support/session_runner'
require_relative '../../games/cribbage_support/cribbage_table'
require_relative '../../games/ninety_nine'
require_relative '../../games/scopa'
require_relative '../../games/mille_bornes'
require_relative '../../games/poker'
require_relative '../../games/backgammon'
require_relative '../../games/billiards'
require_relative '../../games/quiz_party'

games = GameRoomGames
zeros = games::MilleBornes::CARD_ORDER.to_h { |type| ["#{type}_cards", 0] }
thin = zeros.merge('custom_deck'=>true, 'fuel_cards'=>100, 'go_cards'=>1, '25_cards'=>1, 'target_score'=>1000)
# Budgets for plausible long transcripts, not upper bounds on open-ended games.
failures = []
[
  [games::CribbageTable.new, {'score_limit'=>10_000}, 2, (10_000 / 30) * 16],
  [games::Backgammon.new, {'score_limit'=>250, 'variant'=>'long'}, 2, (250.0 / 3).ceil * 60],
  [games::Backgammon.new, {'score_limit'=>7, 'variant'=>'long'}, 2, 13 * 357],
  [games::Billiards.new, {'discipline'=>'three_cushion', 'point_target'=>100, 'race_to'=>25}, 2, 49 * 100],
  [games::QuizParty.new, {'target_score'=>50}, 8, 70 * (2 + 3 * (8 * 2 + 3))],
  [games::Backgammon.new, {'score_limit'=>500}, 2, (500.0 / 3).ceil * 28],
  [games::NinetyNine.new, {'starting_tokens'=>1000}, 8, 8 * 1000],
  [games::Scopa.new, {'score_limit'=>5000}, 2, (5000 / 24) * 36],
  [games::MilleBornes.new, thin, 2, 40 * 90 * 2],
  [games::Poker.new, {'starting_chips'=>100_000, 'blind_interval'=>'never'}, 2, 5000]
].each do |game, settings, seats, required|
  assert(!game.session_history_capacity(game.default_options), "Do not enlarge normal #{game.id} tables")
  options = game.new_game_options(game.table_creation_options(settings))
  assert(!game.options_error(options, player_count:seats), "Invalid fixture: #{game.id}")
  limit = game.session_history_capacity(options) || GameRoomLiveSessionStore::STACK_ENTRIES
  failures << game.id unless limit > required && limit <= 32_768
  restored = game.options_from_json(JSON.generate(options))
  assert(game.session_history_capacity(restored) == game.session_history_capacity(options), "Restore: #{game.id}")
end
assert(failures.empty?, "Long tables using too short a history: #{failures.join(', ')}")
puts 'PASS long card table history budgets and restoration'
