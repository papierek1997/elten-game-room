require_relative "../../support/new_games_fixture"

class JailExitMonopoly < GameRoomGames::Monopoly
  def initialize(cash)
    super()
    @initial_cash = cash
  end

  private

  def initial_state(players, options)
    super.tap do |state|
      state[:positions]["Alice"] = 10
      state[:jail]["Alice"] = 1
      state[:cash]["Alice"] = @initial_cash
    end
  end
end

players = %w[Alice Bob Carol]
repo = NewGames116Repository.new(players)
context = GameRoomGames::ActionContext.new(now: 1000)
options = {"auction_unsold"=>true, "auction_decision_time"=>30}
roll = {"id"=>1, "actor"=>"Alice", "action"=>"roll", "value"=>"1,2,#{'a' * 32}"}

[49, 50, 51].each do |cash|
  game = JailExitMonopoly.new(cash)
  fresh = game.game_start_options(options, players: players)
  session = {"options"=>JSON.generate(fresh)}
  events = [roll]
  current = game.replay(session, events, repo)
  assert(current.state[:cash]["Alice"] == cash - 50, "Wrong jail fee")
  choice = game.automatic_action(current, "Alice", context: context)
  assert(choice && choice["action"] == "decline", "Lost the auction at balance #{cash - 50}")
  current = append_action(game, session, repo, events, current, "Alice", choice, context)
  assert(current.state[:phase] == :auction && current.state[:auction_deadline] == 1030, "No timed auction")
  assert(current.history.none? { |h| h.text.include?("may buy") || h.text.include?("declined") }, "Fictitious choice")
  assert(current.history.count { |h| h.text.include?("cannot afford") } == 1, "Missing or duplicate reason")
  [["Bob", "auction_bid"], ["Carol", "auction_pass"], ["Alice", "auction_pass"]].each do |actor, action|
    selection = {"kind"=>"command", "action"=>action, "amount"=>10}
    current = append_action(game, session, repo, events, current, actor, selection, context)
  end
  assert(current.state[:owners][13] == "Bob" && current.current_player == "Bob", "Wrong owner or next turn")
  assert(current.state[:cash]["Alice"] == cash - 50, "Auction cleared debt")
  assert(JailExitMonopoly.new(cash).replay(session, events, repo).state == current.state, "Cold replay differs")
end

game = JailExitMonopoly.new(49)
legacy = game.game_start_options(options, players: players, fixed: true)
disabled = game.game_start_options({"auction_unsold"=>false}, players: players)
[legacy, disabled].each do |values|
  session = {"options"=>JSON.generate(values)}
  events = [roll, roll.merge("id"=>2, "actor"=>"Bob")]
  replay = game.replay(session, events, repo)
  assert(replay.accepted_events == events, "Invalidated a previously legal next roll")
  assert(replay.history.none? { |e| e.text.include?("Alice may buy") }, "Offered sale despite debt")
end
puts "PASS Monopoly: mandatory jail payment and property auctions across zero cash"
