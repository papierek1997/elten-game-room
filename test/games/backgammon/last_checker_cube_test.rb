require_relative '../../support/private_simulation'
require_relative '../../../games/backgammon'

game = GameRoomGames::Backgammon.new
players = %w[Alice Bob]
initial = GameRoomTest::PrivateSimulation.new_game(game: game, players: players,
  options: {'variant' => 'hyper', 'score_limit' => 7, 'doubling_cube' => true}, seed: 13).replay
choose = lambda do |points, roller, reply, scores|
  replay = initial.dup
  turn = reply ? 1 - roller : roller
  replay.board = points.map { |point| {0 => 2, point => 1} }
  replay.state = initial.state.merge(board: replay.board, turn: turn,
    phase: reply ? :cube_reply : :roll, scores: scores, target: 7, cube: 1)
  replay.current_player = players[turn]
  actions = game.legal_actions(replay, replay.current_player)
  move = GameRoomBots.choose(game.bot_strategy, actions: actions, game: game, replay: replay,
    actor: replay.current_player, random_source: GameRoomRandom::SeededSource.new(9))
  move.fetch('action')
end
2.times do |roller|
  layout = ->(first, second) { roller.zero? ? [first, second] : [second, first] }
  raise 'Passed up a certain win on the next roll' unless choose.call(layout.call(2,1), roller, false, [0,0]) == 'double'
  raise 'Paid double before ever getting a turn' unless choose.call(layout.call(2,1), roller, true, [0,0]) == 'drop'
  # On 6 against 1, nine of the 36 rolls leave the first checker on the board:
  # 1-1, 1-2, 2-1, 1-3, 3-1, 1-4, 4-1, 2-3, 3-2. The defender can take.
  raise 'Refused a one-in-four chance' unless choose.call(layout.call(6,1), roller, true, [0,0]) == 'take'
  raise 'Ignored who moves first when both are on 6' unless choose.call([6,6], roller, true, [0,0]) == 'drop'
  scores = layout.call(6,0)
  raise 'Forfeited the match on refusal' unless choose.call(layout.call(2,1), roller, true, scores) == 'take'
end
puts 'PASS Backgammon final checker: both seats, actual cube choices, quarter chance and match-point refusal'
