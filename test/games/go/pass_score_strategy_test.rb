require_relative '../../support/binary_rule_dictionary'

game = GameRoomGames::Go.new
env = GameRoomSimulation::Environment.new_game(game: game, players: %w[Alice Bob],
  options: {'variant'=>'area', 'size'=>'9', 'komi'=>'7.5'})
holes = [[2,1],[6,1],[2,7],[6,7],[4,4],[4,3]]
black = (0..4).flat_map { |y| (0..8).map { |x| [x,y] } } - holes
white = (5..8).flat_map { |y| (0..8).map { |x| [x,y] } } - holes
until black.empty?
  x,y = black.shift
  raise 'Black prefix rejected' unless env.step({'kind'=>'grid','action'=>'select','x'=>x,'y'=>y}, actor:'Alice') == :ok
  action = if white.empty?
    {'kind'=>'command','action'=>'pass'}
  else
    x,y = white.shift
    {'kind'=>'grid','action'=>'select','x'=>x,'y'=>y}
  end
  raise 'White prefix rejected' unless env.step(action, actor:'Bob') == :ok
end
before = Marshal.dump(env.replay)
current=env.replay; board_scores=Hash.new(0)
calls=TracePoint.new(:call) do |e|
  if e.defined_class==GameRoomGoPosition.singleton_class && e.method_id==:score
    board_scores[e.binding.local_variable_get(:state).equal?(current.state) ? :current : :candidate]+=1
  end
end
chosen = calls.enable do
  GameRoomBots.choose(game.bot_strategy, actions:env.legal_actions, actor:'Alice',
    random_source:GameRoomRandom::SeededSource.new(1), game:game, replay:current, context:env.context)
end
raise "Repeated scoring of unchanged Go board: #{board_scores}" unless board_scores[:current]==1 && board_scores[:candidate]>1
raise 'Bot passes a lost score instead of claiming neutral area' unless chosen.values_at('x','y') == [4,4]
raise 'Scoring analysis mutates real replay' unless before == Marshal.dump(env.replay)
raise 'Chosen improvement rejected' unless env.step(chosen, actor:'Alice') == :ok
scores = GameRoomGoPosition.score(env.replay.state)
raise 'Claim did not turn score into a lead' unless scores[0] > scores[1]
puts 'PASS Go: legal losing-pass prefix, neutral-area improvement, nonmutation'
