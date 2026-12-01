require_relative '../../support/private_simulation'
require_relative '../../support/shared_finish_feedback'
require_relative '../../../games/blackjack'

{'simple'=>1, 'social'=>17}.each do |variant, seed|
  game = GameRoomGames::Blackjack.new
  players = %w[Alice Carol Bob]
  options = game.new_game_options('variant'=>variant, 'round_limit'=>1, 'starting_chips'=>100, 'stake'=>10)
  match = GameRoomTest::PrivateSimulation.new_game(game: game, players: players, options: options, seed: seed)
  previous = nil
  70.times do
    break if match.finished?
    previous = match.replay
    available = match.legal_actions
    choice = available.find { |a| %w[check call stand deal ante dealer].include?(a['action']) } || available.first
    raise 'A normal card action failed' unless choice && match.step(choice) == :ok
  end
  final = match.replay
  raise 'Not the normal ante game' unless final.accepted_events == match.events && match.events.first['action'] == 'ante'
  balances = final.state[:chips]
  leaders = players.select { |p| balances[p] == balances.values.max }
  raise 'Expected two leaders and a losing seat' unless leaders.size == 2
  SharedFinishFeedback.check(game, previous, final, leaders)
end
puts 'PASS simple and social casino Blackjack show the winners of a partial tie'
