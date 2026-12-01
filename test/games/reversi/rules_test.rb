require_relative "../../support/new_board_games"

players = ["Alice", "Bob"]
repository = NewGamesRepository.new(players)
session = { "options" => "{}" }

reversi = GameRoomGames::Reversi.new
reversi_start = reversi.replay(session, [], repository)
assert(reversi.supports_bots?, "Reversi has no bot")
assert(reversi_start.board.length == 8 && reversi_start.board.flatten.compact.length == 4, "Reversi has an invalid initial board")
reversi_actions = reversi.legal_actions(reversi_start, "Alice")
assert(reversi_actions.length == 4, "Reversi does not expose the four opening moves")
occupied_status, = reversi.action_for(
  { "kind" => "grid", "action" => "select", "x" => 3, "y" => 3 },
  reversi_start,
  "Alice"
)
assert(occupied_status == :occupied, "Reversi did not distinguish an occupied field")
assert(reversi.move_error(occupied_status) == "This field is already occupied.", "Reversi did not explain the occupied field")
assert(
  reversi.move_error_for(
    occupied_status,
    selection: { "x" => 3, "y" => 3 },
    replay: reversi_start,
    actor: "Alice"
  ) == "Field D4 is already occupied.",
  "Reversi did not identify the occupied field"
)
empty_invalid_status, = reversi.action_for(
  { "kind" => "grid", "action" => "select", "x" => 0, "y" => 0 },
  reversi_start,
  "Alice"
)
assert(empty_invalid_status == :invalid_move, "Reversi changed its empty illegal-field status")
assert(
  reversi.move_error(empty_invalid_status) == "A disc placed here would not enclose any opposing discs.",
  "Reversi lost its no-enclosure explanation"
)
reversi_events = []
reversi_after = append_surface_action(reversi, session, repository, reversi_events, reversi_start, "Alice", reversi_actions.first)
assert(reversi_after.board.flatten.count(0) == 4, "Reversi did not turn an enclosed disc")
assert(reversi_after.current_player == "Bob", "Reversi did not advance the turn")
assert(
  reversi.describe_event(reversi_events.last, repository, reversi_after, "Bob") == ["Alice, changed fields: D3, D4."],
  "Reversi did not announce every changed field concisely"
)
voluntary_session = session.merge("options" => JSON.generate(reversi.default_options))
voluntary_events = []
start = reversi.replay(voluntary_session, voluntary_events, repository)
pass = append_surface_action(reversi, voluntary_session, repository, voluntary_events, start, "Alice",
  {"kind"=>"command", "action"=>"pass"})
viewers = players + ["Observer"]
viewers.each do |viewer|
  assert(reversi.describe_event(voluntary_events.last, repository, pass, viewer) == ["Alice passes."],
    "The voluntary pass was not announced to #{viewer}")
end

# From the ordinary opening, the 59th placement leaves Bob no legal move.
# Alice moves twice in a row: a generic turn-change notification cannot explain it.
events = []
view = reversi.replay(session, events, repository)
random = Random.new(4)
60.times do |index|
  player = view.current_player
  action = reversi.legal_actions(view, player).sample(random: random)
  view = append_surface_action(reversi, session, repository, events, view, player, action)
  next unless index == 58
  assert(player == "Alice" && view.current_player == player, "Expected Alice to play again after A8")
  viewers.each do |viewer|
    lines = reversi.describe_event(events.last, repository, view, viewer)
    assert(lines.size == 2 && lines.first.start_with?("Alice, changed fields: A8") &&
      lines.last == "Bob has no legal move; the turn is passed.", "Missing or out-of-order pass for #{viewer}")
  end
end
assert(view.finished? && view.winner == "Alice", "A presentation-only change altered the final Reversi result")

puts 'PASS reversi: model rules and presentation'
