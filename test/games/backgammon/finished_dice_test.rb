require_relative "../../support/cat_head_tail"
require_relative "../../../games/backgammon"

game = GameRoomGames::Backgammon.new
players = %w[Alice Bob]
repo = CatHeadTailRepository.new(players)
session = {"options"=>JSON.generate(game.default_options)}
game.define_singleton_method(:initial_game_state) do |options|
  super(options).merge(board: [{0=>14, 1=>1}, {0=>1, 23=>14}], phase: :move, dice: [6, 1])
end
replay = game.replay(session, [cht_event(1, 'Alice', 'move', '1,0,6')], repo)
assert(replay.winner == 'Alice' && replay.state[:scores] == [1,0], "Last checker didn't win one point")
assert(replay.state[:phase] == :finished && replay.state[:dice].empty?, "Finished game still has dice")
(players + ['Watcher']).each do |viewer|
  shortcuts = game.custom_game_shortcuts(replay, viewer)
  grid = shortcuts.find { |s| s.key == 'v' }.default_value
  assert(grid.shortcuts.empty? && grid.header == 'Board', 'Board preview still offers a die')
  assert(shortcuts.find { |s| s.key == 'd' }.message == 'No dice remain to be played.', 'D reads a stale die')
  assert(game.legal_actions(replay, viewer).empty?, 'Game accepts moves after the final checker')
end
# A normal opening, double, acceptance, redouble and refusal award the
# previously accepted stake. The next game is subject to Crawford.
game = GameRoomGames::Backgammon.new
options = game.normalize_options('doubling_cube'=>true, 'score_limit'=>3)
session = {"options"=>JSON.generate(options)}
events = []
play = lambda do |actor, action, value = ""|
  events << cht_event(events.length+1, actor, action, value)
  view = game.replay(session, events, repo)
  assert(view.accepted_events.size == events.size, "Rejected #{action} by #{actor}")
  view
end
move = lambda do |view|
  while view.state[:phase] == :move
    actor = view.current_player
    view = play.call(actor, "move", game.legal_actions(view, actor).first.fetch("move"))
  end
  view
end
move.call(play.call("Alice", "opening", "6,1"))
play.call("Bob", "double")
taken = play.call("Alice", "take")
assert(taken.state[:cube_owner] == 0 && taken.state[:cube] == 2, 'Double did not transfer to the person accepting')
assert(game.legal_actions(taken, "Bob").none? { |a| a["action"] == "double" }, 'Offerer kept the cube')
move.call(play.call("Bob", "roll", "3,2"))
play.call("Alice", "double")
declined = play.call("Bob", "drop")
assert(declined.state[:scores] == [2,0] && declined.state[:crawford], "Redouble refused with incorrect stake")
assert(declined.state[:phase] == :opening && declined.state[:cube] == 1, 'Round did not reset')
crawford = move.call(play.call("Alice", "opening", "6,1"))
assert(game.legal_actions(crawford, "Bob").none? { |a| a["action"] == "double" }, "Doubling was possible in Crawford")
puts 'PASS Backgammon: bearing off with the higher die clears D, V and Space for everyone'
