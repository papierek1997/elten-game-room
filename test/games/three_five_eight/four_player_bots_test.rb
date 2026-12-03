require_relative '../../../lib/game_simulation'
require_relative '../../../games/three_five_eight'
[false,true].each do |exchange|
 game=GameRoomGames::ThreeFiveEight.new
 players=%w[Alice Bob Carol Dan]
 env=GameRoomSimulation::Environment.new_game(game:game,players:players,
  options:{'variant'=>'four','card_exchange'=>exchange,'four_deals_per_player'=>1},seed:17)
 coordinator=GameRoomBots::Coordinator.new
 positions=[]
  600.times do
   break if env.finished?
   replay=env.replay
   state=replay.state
   raise 'Four-player hand did not start with all thirteen cards' if state[:phase]==:choosing_contract && state[:hands].values.any? { |h| h.size!=13 }
   positions << state[:current_trick].size if state[:phase]==:playing
   context=GameRoomGames::ActionContext.new(random_source:env.random_source)
   decision=coordinator.decide(game:game,replay:replay,actor:env.active_actor,context:context,controlled_actors:players,
     simulation_factory:-> { raise 'Unexpected simulation' })
   raise "No bot decision in #{state[:phase]}" unless decision
   raise 'Bot selected illegal action' unless env.legal_actions.include?(decision.action)
   raise 'Bot action refused' unless env.step(decision.action)==:ok
  end
 raise 'Four-player bot match did not finish' unless env.finished? && env.replay.state[:round]==4
 raise 'Not all trick positions exercised' unless positions.uniq.sort==[0,1,2,3]
 raise 'Scores not conserved' unless env.replay.state[:scores].values.sum.zero?
end
puts 'PASS four-player production bot matches, exchanges on/off, every position in a four-card trick'
