require_relative "../support/new_games_fixture"
%w[blackjack blackjack_dice liars_dice war scientific_war domino mexican_train rummy quiz_party categories].each do |game|
  require_relative "../../games/#{game}"
end
include GameRoomGames

players = %w[Alice Bob Carol]
replay = Struct.new(:state, :players) { def finished?; false; end }.new({}, players)
base = {players: players, phase: :play, options: {}, eliminated: {"Alice" => true}, units: players.to_h { |p| [p, [p]] }}
cases = {
  War => {}, ScientificWar => {}, Rummy => {}, Uno => {}, Domino => {}, MexicanTrain => {},
  QuizParty => {tournament_eliminations: [["Alice"]]}, Categories => {departed_players: ["Alice"]},
  Monopoly => {bankrupt: {"Alice" => true}}, LiarsDice => {counts: {"Alice" => 3}},
  Poker => {all_in: {"Alice" => true}, stacks: {"Alice" => 0}},
  Blackjack => {auction: {folded: {"Alice" => true}}},
  BlackjackDice => {chips: {"Alice" => 0}, auction: {folded: {}, contributions: {"Alice" => 20}}}
}
failures = []
cases.each do |klass, fields|
  game = klass.new
  replay.state = base.merge(fields)
  online = game.participant_status(replay, "alice")
  offline = game.participant_status(replay, "alice", connected: false)
  failures << klass.name unless !online.to_s.empty? && offline == "disconnected; #{online}"
end
raise "Missing connection or status: #{failures.join(', ')}" unless failures.empty?
puts "PASS: game status and disconnection remain independent for #{cases.size} games"
