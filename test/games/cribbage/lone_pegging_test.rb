require_relative '../../support/private_simulation'
require_relative '../../../games/cribbage_support/cribbage_table'

# Re-create the actual six-player hand through legal actions; only then
# compare legal continuations, without supplying another person's cards.
game = GameRoomGames::CribbageTable.new
players = %w[Alice Bob Carol Dan Ed Fran]
env = GameRoomTest::PrivateSimulation.new_game(game:game, players:players, seed:541, options:{'score_limit'=>121})
rng = Random.new(541*201+17)
found = false
65.times do
  state, moves = env.replay.state, env.legal_actions
  actor = env.replay.current_player
  break if env.finished? || !actor || moves.empty?
  if actor=='Carol' && state[:sequence]==[8,8] && state[:hands].fetch(actor).sort==%w[7C QD QH] &&
      players.all? { |p| p==actor || state[:hands].fetch(p).empty? }
    found = true
    before = Marshal.dump(env.replay)
    chosen = moves.max_by { |m| game.bot_action_score(env.replay, actor, m, context:env.context) }
    raise 'Throwing away the pair costs two points' unless chosen.fetch('card')=='7C'
    raise 'Deciding changed the hand' unless Marshal.dump(env.replay)==before
    # Complete the pegging phase with each choice. Both continuations enter
    # counting with exactly the same hands; only the pegging points differ.
    final = [%w[7C QD QH], %w[QD 7C QH]].map do |route|
      trial = env.fork
      route.each do |card|
        until (move=trial.legal_actions.find { |m| m['card']==card })
          go=trial.legal_actions.find { |m| m['action']=='crib_go' }
          raise 'Invalid forced Go' unless go && trial.step(go)==:ok
        end
        raise 'Invalid continuation' unless trial.step(move)==:ok
      end
      trial.replay.state
    end
    raise 'Branches ended in different phases' unless final[0][:phase]==final[1][:phase]
    raise 'Expected the pair to earn two extra points' unless final[0][:scores].fetch(actor)-final[1][:scores].fetch(actor)==2
    break
  end
  raise unless env.step(moves.fetch(rng.rand(moves.length)))==:ok
end
raise 'Reference position never occurred' unless found
# Leave the final hand to an actual bot in each supported team arrangement.
# Scores in these games belong to teams, even though turns belong to seats.
[[4, 2, 1], [6, 2, 4], [6, 3, 2]].each do |seats, team, seed|
  game = GameRoomGames::CribbageTable.new
  users = %w[Alice Bob] + GameRoomParticipants.bots_for(1, seats - 2)
  opts = game.with_team_assignment(game.default_options.merge('team_size'=>team),
    players: users, seats: users.each_index.map { |i| i / team })
  env = GameRoomTest::PrivateSimulation.new_game(game:game, players:users, options:opts, seed:seed)
  picker = GameRoomBots::Coordinator.new
  rng = Random.new(seed * 201 + 17)
  alone = false
  85.times do
    r = env.replay
    break if r.state[:phase] == :manual_count
    who = r.current_player
    moves = env.legal_actions
    if GameRoomParticipants.bot?(who)
      if r.state[:phase] == :playing && r.state[:hands].reject { |_, hand| hand.empty? }.keys == [who] &&
          moves.any? { |m| m['kind']=='card' }
        raise 'Invalid team fixture' if r.state.fetch(:scores).key?(who)
        alone = true
      end
      action = picker.decide_next(game:game, replay:r, context:env.context).action
    else
      action = moves.fetch(rng.rand(moves.size))
    end
    raise 'Rejected pegging choice' unless moves.include?(action) && env.step(action)==:ok
  end
  raise "Team game #{seats}/#{team} did not reach counting" unless alone && env.replay.state[:phase] == :manual_count
end
puts 'PASS six-player Cribbage: last hand plays for four rather than two points'
