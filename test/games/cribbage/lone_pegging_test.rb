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
puts 'PASS six-player Cribbage: last hand plays for four rather than two points'
