require_relative '../support/french_tarot'
require_relative '../support/assertions'
require_relative '../../lib/tournaments/game_result'
include GameRoomTest::Assertions

game = GameRoomGames::FrenchTarotTable.new
# Six seats, two completed Push contracts and called partners. Compute neither
# an expected placement nor tied places using the exporter under test.
players = %w[Alice Bob Carol Dan Eve Frank]
options = {'round_limit'=>2, 'tarot_player_counts'=>true, 'tarot_partners'=>true, 'tarot_push'=>true}
env = GameRoomTest::PrivateSimulation.new_game(game: game, players: players, options: options, seed: 3)
FrenchTarotFixture.finish(env, contract: 'pousse')
roster = players.map.with_index { |name,i| {'account'=>name.downcase,'username'=>name,'seat'=>i} }
before = env.replay.state[:scores].dup
result = GameRoomTournaments::GameResult.from_replay(game: game, replay: env.replay, players: roster,
  options: options, event_count: env.events.size, result_policy: GameRoomTournaments::GameResult::CURRENT_RESULT_POLICY)
assert_equal(%w[eve], result.fetch('winners'))
assert_equal([%w[eve],%w[dan],%w[alice bob carol],%w[frank]], result.fetch('places'))
assert_equal(nil, result.fetch('scores'), 'Tarot has no tournament small-point policy')
assert_equal(before, env.replay.state[:scores], 'Export changed the original per-seat scores')
puts 'PASS French Tarot tournament: two Push deals, partner fractions, tied places and no small points'
