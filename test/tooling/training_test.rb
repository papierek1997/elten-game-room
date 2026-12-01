require_relative '../../lib/game_bots'
raise 'training strategy leaked into runtime' if GameRoomBots.const_defined?(:LearnedStrategy, false)

def _(text)
  text
end

require_relative "../../tools/training/game_training"
require_relative "../../games/tic_tac_toe"

def assert(condition, message)
  raise message if !condition
end

policy = GameRoomTraining::PolicyTable.new
policy.update("state", "left", 1.0)
policy.update("state", "left", 0.0)
policy.update("state", "right", -1.0)
assert(policy.visits("state", "left") == 2, "policy visits were not counted")
assert(policy.value("state", "left") == 0.5, "policy average was calculated incorrectly")
assert(policy.best_action("state", ["left", "right"]) == "left", "policy selected the weaker action")
restored = GameRoomTraining::PolicyTable.from_json(policy.to_json)
assert(restored.value("state", "left") == 0.5, "serialized policy changed its values")

game = GameRoomGames::TicTacToe.new
first_players = GameRoomParticipants.bots_for(1, 2)
second_players = GameRoomParticipants.bots_for(99, 2)
first_empty = GameRoomSimulation::Environment.new_game(game: game, players: first_players, seed: 1)
second_empty = GameRoomSimulation::Environment.new_game(game: game, players: second_players, seed: 1)
assert(
  game.bot_state_key(first_empty.replay, first_players.first) == game.bot_state_key(second_empty.replay, second_players.first),
  "learned states depend on a table-specific computer id"
)
trainer = GameRoomTraining::SelfPlayTrainer.new(
  game: game,
  policy: GameRoomTraining::PolicyTable.new,
  epsilon: 0.25
)
report = trainer.train(episodes: 12, seed: 500)
assert(report.episodes == 12, "self-play skipped episodes")
assert(report.unfinished == 0, "a self-play episode did not finish")
assert(trainer.policy.state_count > 0, "self-play did not learn any states")
assert(trainer.policy.decision_count > 0, "self-play did not learn any decisions")

tournament = GameRoomTraining::Tournament.new(
  game: game,
  competitors: {
    "random" => GameRoomBots::RandomStrategy.new,
    "heuristic" => GameRoomBots::HeuristicStrategy.new
  }
)
tournament_report = tournament.run(seeds: [10, 11, 12])
assert(tournament_report.matches == 6, "the tournament did not swap seats for every seed")
assert(tournament_report.ratings.keys.sort == ["heuristic", "random"], "the tournament did not rate both strategies")
assert(tournament_report.results.all? { |entry| entry[:result].finished? }, "a tournament match did not finish")

puts "Bot training and tournament tests passed"

# A team id denotes different people after a seat rotation. The report counts
# the real lineup, never a fictional "team:0" strategy or second-place rewards.
require_relative "../../games/spades"
lineup = %w[Blue Amber Cyan Red]
chooser = Class.new do
  def choose(actions:, actor:, random_source:)
    actions.find { |action| action['bid'] == 1 } || GameRoomBots.random_choice(actions, random_source)
  end
end.new
teams = GameRoomTraining::Tournament.new(game: GameRoomGames::Spades.new, competitors: lineup.to_h { |n| [n, chooser] },
  options: {'team_size'=>2, 'score_limit'=>10}, max_actions: 1200)
paired = teams.run_lineups([lineup, lineup.rotate(1)].map { |seats| {names: seats, seed: 13} })
assert(paired.results.all? { |row| row[:result].finished? && !row[:result].draw }, "Training fixture did not finish")
expected = Hash.new(0)
paired.results.each do |entry|
  match = entry[:result]
  assert(match.rewards.values.sort == [-1.0, -1.0, 1.0, 1.0], "Not a complete two-team finish")
  match.players.each_with_index { |player,i| expected[entry[:lineup].fetch(i)] += 1 if match.rewards.fetch(player) == 1.0 }
end
assert(expected == paired.wins && paired.ratings.empty?, "Team win credited to a side id or to the wrong competitor")

# Six-episode extraction regression on a separate seed and fresh policy.
policy = GameRoomTraining::PolicyTable.new
trainer = GameRoomTraining::SelfPlayTrainer.new(game: GameRoomGames::TicTacToe.new, policy: policy)
report = trainer.train(episodes: 6, seed: 38)
raise "training did not finish after extraction" unless report.episodes == 6 && report.unfinished == 0
raise "training did not update policy" unless policy.state_count > 0 && policy.decision_count > 0
puts "PASS LearnedStrategy loads only from training and completes six deterministic self-play episodes"

require_relative '../../games/poker'
require_relative '../../games/roulette'
require_relative '../../games/scopa'
require_relative '../../games/billiards'
pool = GameRoomGames::Billiards.new
[{}, {'layout'=>'single'}].zip([10, 2]).each do |opts, expected_count|
  env = GameRoomSimulation::Environment.new_game(game:pool, players:first_players, options:opts, seed:10)
  assert(env.replay.state[:balls].size == expected_count, 'Offline rack differs from a newly created table')
end
racks = [11,11,12].zip([first_players,first_players.reverse,first_players]).map do |seed,players|
  env = GameRoomSimulation::Environment.new_game(game:pool, players:players, options:{'discipline'=>'english'}, seed:seed)
  opts = JSON.parse(env.session.fetch('options'))
  assert(opts.fetch('rack_seed').between?(0,2**31-1), 'Invalid competition rack seed')
  assert(pool.game_start_options(opts,players:players,fixed:true) { raise 'A fixed rack was redrawn' } == opts,
    'Resuming a fixed match must keep its original rack')
  opts.fetch('rack_seed')
end
assert(racks[0]==racks[1] && racks[0]!=racks[2], 'A seat swap must not change the seeded opening rack')
openers = (1..32).map do |seed|
  env = GameRoomSimulation::Environment.new_game(game: game, players: first_players, seed: seed)
  assert(env.events.map { |e| e['action'] } == ['tic_tac_toe_start'], 'Training skipped the real random first turn')
  env.replay.current_player
end
assert(openers.uniq.sort == first_players.sort, 'Training always gave the same seat the opening')
poker = GameRoomSimulation::Environment.new_game(game: GameRoomGames::Poker.new,
  players: first_players, options: {'small_blind' => 50})
assert(JSON.parse(poker.session['options']).values_at('small_blind','big_blind') == [50,100], 'Training used obsolete blinds')
passer = Class.new { def choose(actions:, **); actions.find { |a| a['action'] == 'ready' } || actions.first; end }.new
competitors = {'First'=>passer,'Second'=>passer}
social = GameRoomTraining::Tournament.new(game: GameRoomGames::Roulette.new, competitors: competitors,
  options: {'mode'=>'social', 'round_limit'=>1}, max_actions: 8).run(seeds:[1])
assert(social.matches == 2 && social.unfinished.zero?, 'A game supporting solo and pairs refused a legal tournament')
begin
  GameRoomTraining::Tournament.new(game: GameRoomGames::Scopa.new, competitors: competitors,
    options: {'team_size'=>2}).run(seeds:[1])
  raise 'Invalid two-person doubles were counted as a training match'
rescue ArgumentError => error
  assert(error.message.include?('four or six'), 'Invalid teams did not explain the game constraint')
end
puts 'PASS offline new-table rules, real blinds and variant-dependent training roster'
