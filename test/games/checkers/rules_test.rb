require_relative "../../support/new_board_games"

players = ["Alice", "Bob"]
repository = NewGamesRepository.new(players)
session = { "options" => "{}" }

checkers = GameRoomGames::Checkers.new
defaults = checkers.default_options
assert(defaults["board_size"] == 8, "Checkers does not default to the classic 64-field board")
assert(defaults["rules"] == GameRoomGames::Checkers::CLASSIC_RULES, "Checkers does not default to the classic rule set")
checkers_start = checkers.replay(session, [], repository)
assert(checkers_start.board.flatten.count { |piece| piece == "0m" } == 12, "Checkers does not give the first player 12 pieces")
assert(checkers_start.board.flatten.count { |piece| piece == "1m" } == 12, "Checkers does not give the second player 12 pieces")
assert(checkers.legal_actions(checkers_start, "Alice").length == 7, "Checkers has an invalid opening move count")
searches = 0
TracePoint.new(:call) { |call| searches += 1 if call.self.equal?(checkers) && call.method_id == :moves_for_state }.enable do
  5.times do
    own = checkers.surface_spec(checkers_start, "Alice")
    assert(!own.selectable.empty?, "Cached opening moves vanished from the board")
    assert(checkers.surface_spec(checkers_start, "Observer").selectable.empty?, "Observer was offered a move")
  end
end
assert(searches.zero?, "Redrawing an unchanged board repeated the legal-move search #{searches} times")
checkers_surface = checkers.surface_spec(checkers_start, "Alice")
assert(checkers_surface.default_coordinate_label_set == "numeric", "Checkers does not default to draughts numbering")
assert(checkers_surface.coordinate_label_sets["numeric"][7][1] == "1", "Checkers numbering does not begin at the upper left playable field")
assert(checkers_surface.coordinate_label_sets["numeric"][0][0] == "29", "Checkers numbering does not end on the lower rows")
assert(checkers_surface.coordinate_label_sets["algebraic"][0][1] == "B1", "Checkers algebraic notation omits a light field")
assert(checkers_surface.coordinate_label_sets["algebraic"][0][0] == "A1", "Checkers algebraic notation omits a playable field")
assert(checkers_surface.navigable_by_coordinate_label_set["numeric"] == nil, "Checkers numeric notation does not expose the physical 64-field board")
assert(checkers_surface.silent_positions_by_coordinate_label_set["numeric"].length == 32, "Checkers numeric notation does not silence all 32 unplayable fields")
assert(checkers_surface.silent_sound == "ding", "Checkers unplayable fields do not use the agreed sound")
checkers_empty_message = checkers_surface.origin_error.call([0, 0], "A1", nil, ->(position) { position.join(",") })
assert(checkers_empty_message == "Field A1 is empty.", "Checkers did not explain an empty field")
checkers_opponent_position = checkers_start.board.each_with_index.lazy.flat_map do |row, y|
  row.each_with_index.filter_map { |piece, x| [x, y] if piece.to_s.start_with?("1") }
end.first
checkers_opponent_piece = checkers_surface.pieces[checkers_opponent_position[1]][checkers_opponent_position[0]]
checkers_opponent_message = checkers_surface.origin_error.call(
  checkers_opponent_position,
  "opponent field",
  checkers_opponent_piece,
  ->(position) { position.join(",") }
)
assert(checkers_opponent_message.include?("belongs to your opponent"), "Checkers did not explain an opponent's piece")
assert(checkers_surface.navigable_by_coordinate_label_set.key?("algebraic") && checkers_surface.navigable_by_coordinate_label_set["algebraic"] == nil, "Checkers algebraic notation does not expose the full board")
assert(checkers_surface.pieces[0][0].label == "white man", "Checkers does not describe a piece by colour and kind")
assert(checkers_surface.default_orientation == "normal", "The first checkers player does not start at the bottom")
assert(checkers.surface_spec(checkers_start, "Bob").default_orientation == "rotated", "The second checkers player does not start at the bottom")
checkers_shortcuts = checkers.game_shortcuts(checkers_start, "Alice")
watch = checkers.game_shortcuts(checkers_start, 'Watcher').select { |k| k.action_name == 'navigate_piece' }
assert(watch.map { |k| [k.modifiers,k.payload['owner']] } == [[[],'Alice'],[[:shift],'Bob']], 'Observer navigation changed sides')
assert(watch.all? { |k| k.label.include?(k.payload['owner']) && k.payload['empty_message'].include?(k.payload['owner']) },
  'An observer is told that they or their opponent have no kings')
assert(checkers_shortcuts.any? { |shortcut| shortcut.key == "k" && shortcut.modifiers.empty? && shortcut.kind == :surface }, "Checkers K does not navigate through the player's kings")
assert(checkers_shortcuts.any? { |shortcut| shortcut.key == "k" && shortcut.modifiers == [:shift] && shortcut.kind == :surface }, "Checkers Shift+K does not navigate through opposing kings")
assert(checkers_shortcuts.any? { |shortcut| shortcut.key == "h" && shortcut.modifiers == [:control] }, "Checkers has no notation shortcut")
assert(checkers_shortcuts.any? { |shortcut| shortcut.key == "h" && shortcut.modifiers == [:control, :shift] }, "Checkers has no orientation shortcut")
international_session = { "options" => '{"board_size":10}' }
international = checkers.replay(international_session, [], repository)
international_labels = checkers.surface_spec(international, "Alice").coordinate_label_sets["numeric"]
assert(international_labels[9][1] == "1", "International checkers does not begin with field 1")
assert(international_labels[6][8] == "20", "International checkers does not end the upper setup on field 20")
assert(international_labels[5][1] == "21" && international_labels[4][8] == "30", "International checkers middle fields are not 21 through 30")
assert(international_labels[3][1] == "31" && international_labels[0][8] == "50", "International checkers lower setup is not 31 through 50")
checkers_events = []
checkers_after = append_surface_action(
  checkers, session, repository, checkers_events, checkers_start, "Alice", checkers.legal_actions(checkers_start, "Alice").first
)
assert(
  checkers.describe_event(checkers_events.last, repository, checkers_after, "Bob").to_s.include?("white man from"),
  "Checkers did not expose its move announcement"
)
numeric_history = checkers.history_entries_for_display(
  checkers_after,
  "Alice",
  surface_state: { "coordinate_label_set" => "numeric" }
)
algebraic_history = checkers.history_entries_for_display(
  checkers_after,
  "Alice",
  surface_state: { "coordinate_label_set" => "algebraic" }
)
assert(numeric_history.last.text.include?("from 21 to 17"), "Checkers default history lost draughts field numbering")
assert(algebraic_history.last.text.include?("from A3 to B4"), "Checkers history did not apply the local algebraic-notation filter")
assert(checkers_after.history.last.text.include?("from 21 to 17"), "The local history filter changed the authoritative replay history")
next_checkers = append_surface_action(checkers, session, repository, checkers_events, checkers_after, 'Bob',
  checkers.legal_actions(checkers_after, 'Bob').first)
renderer = GameRoomGames::Checkers.new
rendered = []
renderer.define_singleton_method(:checkers_move_history_text) do |data, notation:|
  rendered << data
  super(data, notation: notation)
end
spoken = renderer.describe_event_for_display(checkers_events.first, repository, next_checkers, 'Watcher',
  surface_state: {'coordinate_label_set'=>'algebraic'})
assert(spoken == algebraic_history.last.text && rendered.one?, 'Speaking one move formatted another move or lost its notation')
capture_board = Array.new(8) { Array.new(8) }
capture_board[2][0] = "0m"
capture_board[2][4] = "0m"
capture_board[3][1] = "1m"
capture_state = checkers_start.state.merge(board: capture_board, current_player: "Alice", forced_from: nil)
capture_replay = GameRoomGames::Replay.new(
  board: capture_board,
  players: checkers_start.players,
  current_player: "Alice",
  winner: nil,
  draw: false,
  accepted_events: [],
  history: checkers_start.history,
  state: capture_state
)
capture_actions = checkers.legal_actions(capture_replay, "Alice")
assert(capture_actions.length == 1, "Mandatory capture did not suppress ordinary checkers moves")
assert(capture_actions.first["to_x"] == 2 && capture_actions.first["to_y"] == 4, "Checkers generated the wrong capture")
capture_surface = checkers.surface_spec(capture_replay, "Alice")
[[checkers_surface, [2,2], [7,7], 'cannot capture'],
 [capture_surface, [0,2], [1,3], 'empty landing field']].each do |surface, from, to, explanation|
  %w[numeric algebraic].each do |notation|
    labels = surface.coordinate_label_sets.fetch(notation)
    name = ->((x,y)) { labels[y][x] }
    message = surface.destination_error.call(from, to, name.call(from), name.call(to),
      surface.pieces[from[1]][from[0]], surface.pieces[to[1]][to[0]], name)
    assert(message.include?(explanation) && message.include?(name.call(to)), "Incorrect capture advice: #{message}")
  end
end
non_capturing_piece = capture_surface.pieces[2][4]
mandatory_message = capture_surface.origin_error.call(
  [4, 2],
  "unused piece",
  non_capturing_piece,
  ->(position) { position == [0, 2] ? "21" : position.join(",") }
)
assert(
  mandatory_message == "Capturing is mandatory. Choose a piece on 21.",
  "Checkers did not identify mandatory capturing or the selectable piece"
)
# A shorter capture is illegal; with the additional king tiebreaker,
# only the king may start one of the two maximum-length sequences.
priority_board = Array.new(8) { Array.new(8) }
priority_board[0][0] = "0k"
priority_board[0][4] = priority_board[6][2] = "0m"
[[1,1],[3,3],[5,1],[3,5]].each { |x,y| priority_board[y][x] = "1m" }
[false, true].each do |prefer_king|
  priority = capture_replay.dup
  priority.board = priority_board
  rules = GameRoomGames::Checkers::CLASSIC_RULES
  rules |= GameRoomGames::Checkers::KING_PRIORITY if prefer_king
  priority.state = capture_state.merge(board: priority_board, rules: rules)
  valid = checkers.available_board_moves(priority, "Alice").map(&:from).uniq
  assert(valid.sort == (prefer_king ? [[0,0]] : [[0,0],[2,6]]), "Unexpected priority fixture: #{valid}")
  ui = checkers.surface_spec(priority, "Alice")
  %w[numeric algebraic].each do |notation|
    labels = ui.coordinate_label_sets.fetch(notation)
    name = ->((x,y)) { labels[y][x] }
    expected = valid.map(&name).sort
    message = ui.origin_error.call([4,0], name.call([4,0]), ui.pieces[0][4], name)
    assert(message.include?("longest capture") && message.split("Choose: ").last.chomp(".").split(", ").sort == expected,
      "Capture advice includes an unavailable piece: #{message}")
    next unless prefer_king
    king_tip = ui.origin_error.call([2,6], name.call([2,6]), ui.pieces[6][2], name)
    assert(king_tip.include?("king has priority") && king_tip.end_with?("#{name.call([0,0])}."), king_tip)
  end
end
sequence_board = Array.new(8) { Array.new(8) }
sequence_board[2][0] = "0m"
sequence_board[3][1] = "1m"
sequence_board[5][3] = "1m"
sequence_state = checkers_start.state.merge(
  board: sequence_board, current_player: "Alice", forced_from: nil, last_to: nil,
  captured_this_turn: false, promoted_this_turn: false
)
position_copies = 0
positions = sequence_state.fetch(:positions).dup
positions.define_singleton_method(:dup) { position_copies += 1; super() }
sequence_state[:positions] = positions
unchanged_board = sequence_board.map(&:dup)
first_jump = checkers.send(:moves_for_state, sequence_state, "Alice").first
assert(position_copies.zero? && sequence_board == unchanged_board && sequence_state.fetch(:capture_blockers, []).empty?,
  'A capture preview copied the repetition log or altered the real board')
committed = checkers.send(:duplicate_state, sequence_state)
assert(position_copies == 1 && !committed.fetch(:positions).equal?(positions), 'Real moves share a mutable repetition log')
checkers.send(:apply_move!, sequence_state, first_jump, "Alice")
assert(sequence_state[:forced_from] == [2, 4], "Checkers did not retain the moving piece during a multiple capture")
pending = checkers_start.dup
pending.state, pending.board = sequence_state, sequence_state[:board]
blocker = [1, 3]
blocked_text = 'Captured piece. This square stays blocked until the capture ends.'
%w[Alice Bob Observer].each do |viewer|
  board = checkers.surface_spec(pending, viewer)
  assert(board.cell_labels.dig(3, 1) == blocked_text && board.pieces[3][1].nil? &&
    !board.selectable.include?(blocker), 'Blocked field was announced as empty or became a playable piece')
end
board = checkers.surface_spec(pending, 'Alice')
assert(board.selectable == [[2, 4]], 'A copied projection reused moves from its previous board')
assert(board.origin_error.call(blocker, 'B4', nil, ->(_) { 'B4' }) == blocked_text, 'Blocked origin called empty')
assert(board.destination_error.call([2,4], blocker, 'C5', 'B4', board.pieces[4][2], nil, ->(_) { 'B4' }) == blocked_text,
  'Unavailable landing square did not explain pending capture')
second_jump = checkers.send(:moves_for_state, sequence_state, "Alice").first
assert(second_jump.from == [2, 4] && second_jump.to == [4, 6], "Checkers did not expose the continuation of a multiple capture")
checkers.send(:apply_move!, sequence_state, second_jump, 'Alice')
checkers.send(:finish_turn!, sequence_state, 'Alice', 2, [])
assert(checkers.surface_spec(pending, 'Observer').cell_labels.nil?, 'Captured-piece labels survived the turn')
instant = checkers_start.state.merge(board: Array.new(8) { Array.new(8) },
  rules: checkers_start.state[:rules] & ~GameRoomGames::Checkers::DEFER_CAPTURE_REMOVAL)
instant[:board][2][0], instant[:board][3][1], instant[:board][5][3] = '0m', '1m', '1m'
checkers.send(:apply_move!, instant, checkers.send(:moves_for_state, instant, 'Alice').first, 'Alice')
pending.state = instant
assert(instant[:forced_from] && checkers.surface_spec(pending, 'Observer').cell_labels.nil?, 'Immediate removal left a ghost piece')
promotion_board = Array.new(8) { Array.new(8) }
promotion_board[6][0] = "0m"
promotion_state = checkers_start.state.merge(
  board: promotion_board, current_player: "Alice", forced_from: nil, last_to: nil,
  captured_this_turn: false, promoted_this_turn: false
)
checkers.send(:apply_move!, promotion_state, GameRoomGames::BoardMove.new(from: [0, 6], to: [1, 7]), "Alice")
assert(promotion_state[:board][7][1] == "0k", "Checkers did not promote a man on the final row")

puts 'PASS checkers: model rules and presentation'
