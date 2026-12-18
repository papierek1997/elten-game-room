require_relative '../../support/new_board_games'
require_relative '../../../games/ludo_two_gates'

FINISH = GameRoomGames::Ludo::FINISH_PROGRESS
decide = lambda do |game, state|
  replay = GameRoomGames::Replay.new(players: state[:players], current_player: state[:current_player],
    state: state, history: [], accepted_events: [])
  before = Marshal.dump(state)
  choice = game.legal_actions(replay, state[:current_player]).max_by { |action| game.bot_action_score(replay, state[:current_player], action) }
  assert(Marshal.dump(state) == before, "#{game.id}: scoring changed the position")
  choice['pawn'].to_i
end

[GameRoomGames::Ludo.new, GameRoomGames::LudoTwoGates.new].each do |game|
  size = game.send(:pawns_per_player)
  lap = game.send(:outer_length)
  blank = lambda do |roll|
    state = game.send(:initial_state, %w[Alice Bob], game.default_options)
    state.merge!(phase: :moving, roll: roll)
  end
  progress_at = ->(player, square) { (square - game.send(:entry_index, player, 0)) % lap }

  # Bob wins with a 6. Alice can bring a pawn home or send Bob's last one back.
  state = blank.call(3)
  state[:pawns][1] = [51] + [FINISH] * (size - 1)
  square = game.send(:global_track_index, 1, 0, 51)
  hunter = (square - 3) % lap
  # Choose whichever of Alice's bases can still reach that square.
  pawn = (0...size).step(4).find { |index| ((hunter - game.send(:entry_index, 0, index / 4)) % lap) < 49 }
  state[:pawns][0] = [FINISH] * size
  state[:pawns][0][pawn] = (hunter - game.send(:entry_index, 0, pawn / 4)) % lap
  home = pawn == 0 ? 1 : 0
  state[:pawns][0][home] = FINISH - 3
  assert(decide.call(game, state) == pawn, "#{game.id}: the bot let Bob win instead of capturing the last pawn")
  # Winning at once is still better than any capture.
  state[:pawns][0] = [FINISH] * size
  state[:pawns][0][home] = FINISH - 3
  assert(game.send(:bot_pawn_score, state, 0, home) == GameRoomGames::Ludo::WINNING_SCORE, "#{game.id}: a win is not decisive")

  # The winning chance counts exact rolls and up to two rolls after sixes,
  # including a six that moves nothing: 1/6 + 1/36 + 1/216 two squares away.
  risk = blank.call(3)
  risk[:pawns][1] = [FINISH - 2] + [FINISH] * (size - 1)
  chance = -> { game.send(:rival_win_risk, risk, 0).round(6) }
  assert(chance.call == (43 / 216.0).round(6), "#{game.id}: wrong chance of an exact finish")
  risk[:pawns][1][0] = FINISH - 8
  assert(chance.call == (7 / 216.0).round(6), "#{game.id}: the roll after a six was not counted")
  risk[:options] = risk[:options].merge('extra_on_six' => false)
  assert(chance.call.zero?, "#{game.id}: an impossible extra roll was counted")
  risk[:options] = risk[:options].merge('exact_finish' => false)
  risk[:pawns][1][0] = FINISH - 2
  assert(chance.call == (5 / 6.0).round(6), "#{game.id}: a higher finishing roll was not counted")

  # Forming a blockade in front of a rival is worth more than an equal step
  # elsewhere, and splitting it costs at least as much as it gave.
  wall = blank.call(2)
  wall[:pawns][0][0] = 20
  wall[:pawns][0][1] = 18
  wall[:pawns][1][0] = progress_at.call(1, 17)
  moved = wall.merge(pawns: wall[:pawns].map(&:dup))
  moved[:pawns][0][1] = 20
  gain = game.send(:blockade_change, wall, moved, 0, 1, 18, 20)
  loss = game.send(:blockade_change, moved, wall, 0, 1, 20, 18)
  assert(gain.positive? && loss <= -gain, "#{game.id}: blockade valued at #{gain}/#{loss}")
  wall[:options] = wall[:options].merge('blockades' => false)
  assert(game.send(:blockade_change, wall, moved.merge(options: wall[:options]), 0, 1, 18, 20).zero?, "#{game.id}: disabled blockades still count")
end
puts 'PASS Ludo bots: last-pawn defence, immediate win, winning chance and blockades in both games'
