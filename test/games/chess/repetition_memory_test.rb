require_relative '../../support/new_board_games'

game = GameRoomGames::Chess.new
env = GameRoomSimulation::Environment.new_game(game: game, players: %w[Alice Bob])
positions = env.replay.state.fetch(:positions)
copies = 0
monitor = TracePoint.new(:c_call) { |t| copies += 1 if t.self.equal?(positions) && t.method_id == :dup }
game.instance_variable_set(:@chess_moves_cache, {})
actions = monitor.enable { env.legal_actions }
assert(actions.size == 20 && copies.zero?, "Testing the opening king's safety copied the repetition ledger #{copies} times")

# A pawn resets the clock and the reachable repetition history, but the
# knight manoeuvres after it must still count, including the third occurrence.
moves = %w[g1f3 g8f6 f3g1 f6g8 e2e4] + %w[g8f6 g1f3 f6g8 f3g1] * 2
moves.each_with_index do |notation, i|
  xy = ->(square) { [square[0].ord - 'a'.ord, square[1].to_i - 1] }
  from, to = xy.call(notation[0,2]), xy.call(notation[2,2])
  action = env.legal_actions.find { |a| a.values_at('from_x','from_y') == from && a.values_at('to_x','to_y') == to }
  assert(action && env.step(action) == :ok, "Illegal move #{notation}")
  state = env.replay.state
  assert(state[:positions].size == 1 && state[:halfmove].zero?, 'Kept positions before e2-e4') if i == 4
  assert(!env.finished?, 'Premature draw') if i < moves.size - 1
end
assert(env.replay.draw && env.replay.state[:draw_reason] == :repetition, 'Missed the third occurrence after e2-e4')
puts 'PASS legal move generation does not copy repetition history; irreversible moves forget only unreachable positions'
