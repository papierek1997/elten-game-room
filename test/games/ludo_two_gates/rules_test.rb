# encoding: UTF-8
require_relative "../../support/new_board_games"
require_relative "../../../games/ludo_two_gates"

Game = GameRoomGames::LudoTwoGates
game = Game.new
players = %w[Alice Bob Carol Dave]
repository = NewGamesRepository.new(players)
session = { "options" => "{}" }

assert(game.id == "ludo_two_gates", "Wrong game ID")
assert(game.minimum_players == 2 && game.maximum_players == 4, "Wrong player limits")
assert(game.default_options.except("base_exit") == GameRoomGames::Ludo.new.default_options.except("enter_on_six", "enter_on_one"),
  "Two-gate Ludo should start from the classic rule defaults")
assert(game.session_history_capacity(game.default_options) == 32_768, "Long games do not request the larger history")

# One list replaces the two base-exit checkboxes; the three-sixes rule is
# offered only while a six grants another roll.
{"one_or_six" => [1, 6], "six" => [6], "any" => [1, 2, 3, 4, 5, 6]}.each do |choice, rolls|
  exits = (1..6).select do |roll|
    game.replay({"options" => JSON.generate("base_exit" => choice)},
      [{"id" => 1, "actor" => "Alice", "action" => "roll", "value" => roll.to_s}], repository).state[:phase] == :moving
  end
  assert(exits == rolls, "Base exit #{choice} allows #{exits}")
end
# New settings offer only ordinary Ludo rolls; "any" above stays readable for
# tables and saves created while it was offered.
offered = game.option_editor_definitions.find { |option| option.key == "base_exit" }
assert(offered.choices.map(&:value) == %w[one_or_six six] && offered.default == "one_or_six", "New tables offer the wrong exit rolls")
assert(game.options_from_json(JSON.generate("base_exit" => "any"))["base_exit"] == "any", "An existing any-roll table changed its rule")
three = game.option_definitions.find { |option| option.key == "three_sixes" }
assert(game.option_visible?(three, {"extra_on_six" => true}) && !game.option_visible?(three, {"extra_on_six" => false}),
  "Three sixes stay visible without the extra roll")

# Start: eight pawns per player, all in their bases.
start = game.replay(session, [], repository)
assert(start.state[:pawns].all? { |pawns| pawns == [-1] * 8 }, "Pawns do not start in their bases")
two_player = game.replay(session, [], NewGamesRepository.new(%w[Alice Bob]))
assert(two_player.state[:pawns].length == 2, "Two-player start has the wrong roster")
own = game.game_shortcuts(start, "Alice").find { |s| s.key == "p" && s.modifiers.empty? }
assert(own.message == "Alice: In base A: 4; In base B: 4.", "P does not report both bases: #{own.message}")
gates = game.game_shortcuts(start, "Bob").find { |s| s.key == "g" }
assert(gates.message == "Bob: Base A: enters at track 14, finishes in home lane B before track 66; Base B: enters at track 66, finishes in home lane A before track 14.",
  "G does not describe Bob's gates: #{gates.message}")
all_list = game.game_shortcuts(start, "Alice").find { |s| s.key == "v" && s.modifiers == [:shift] }
assert(all_list.choices.map(&:label) == players.flat_map { |name| ["#{name}, base A, 4 pawns", "#{name}, base B, 4 pawns"] },
  "Shift+V does not group waiting pawns: #{all_list.choices.map(&:label).inspect}")

# Spectators get everyone's gates and positions, not commands about own pawns.
watching = game.game_shortcuts(start, "Watcher")
assert(watching.none? { |s| %w[p v].include?(s.key) && s.modifiers.empty? }, "A spectator is offered commands for own pawns")
assert(players.all? { |name| watching.find { |s| s.key == "g" }.message.include?("#{name}: Base A") }, "A spectator cannot read every gate")
assert(watching.find { |s| s.key == "p" && s.modifiers == [:shift] }.label == "read all players' pawn positions", "Shift+P mentions opponents to a spectator")

# A six offers one exit per base, not eight identical choices.
events = [{ "id" => 1, "actor" => "Alice", "action" => "roll", "value" => "6" }]
rolled = game.replay(session, events, repository)
actions = game.legal_actions(rolled, "Alice")
assert(actions.map { |a| a["pawn"] } == %w[0 4], "A six should offer exactly one exit per base: #{actions.inspect}")
labels = game.surface_spec(rolled, "Alice").items.map(&:label)
assert(labels == ["Alice, base A; will move to track 1; safe field", "Alice, base B; will move to track 53; safe field"],
  "Exit choices are not described by base and gate: #{labels.inspect}")
after = append_surface_action(game, session, repository, events, rolled, "Alice", actions.last)
assert(after.state[:pawns][0][4] == 0 && after.state[:pawns][0].count(0) == 1, "The pawn did not leave base 2")
assert(after.current_player == "Alice" && after.state[:phase] == :awaiting_roll, "A six did not grant another roll")
assert(game.describe_event(events.last, repository, after, "Bob").any? { |m| m == "Alice moved a pawn from base B to track 53." },
  "Leaving base 2 was not announced with its gate")
replayed = game.replay(session, events, repository)
assert(replayed.state[:pawns] == after.state[:pawns], "Replay is not deterministic")

# Geometry: a pawn travels half the board and finishes beside the other gate.
state = game.send(:initial_state, players, game.default_options)
label = ->(player, pawn, progress) { game.send(:progress_label, player, pawn, progress) }
assert(label.(0, 0, 51) == "track 52", "Base 1 pawn's last track square is wrong")
assert(label.(0, 0, 52) == "home lane B, square 1 of 6", "Base A pawn does not turn into home lane B")
assert(label.(0, 4, 51) == "track 104", "Base 2 pawn's last track square is wrong")
assert(label.(0, 4, 52) == "home lane A, square 1 of 6", "Base B pawn does not turn into home lane A")
assert(label.(1, 4, 50) == "track 12", "Bob's base 2 pawn does not wrap past square 104")
assert(label.(0, 0, Game::FINISH_PROGRESS) == "finish", "Finish label is wrong")

# Exact finish.
state[:phase] = :moving
state[:roll] = 3
state[:pawns][0] = [55, -1, -1, -1, -1, -1, -1, -1]
assert(!game.send(:legal_pawn_indices, state, 0).include?(0), "A pawn overshot the finish")
state[:roll] = 2
assert(game.send(:legal_pawn_indices, state, 0).include?(0), "An exact finishing roll was rejected")

# Captures across gates: Bob's base 2 pawn on track 70 (progress 4) is hit by
# Alice's base 2 pawn moving from track 67 (progress 14) with a 3.
cap = game.send(:initial_state, players, game.default_options)
cap[:current_player] = "Alice"
cap[:phase] = :moving
cap[:roll] = 3
cap[:pawns][0][4] = 14
cap[:pawns][1][5] = 4
history = []
game.send(:apply_pawn_move_index!, cap, "Alice", 0, 4, 900, history)
assert(cap[:pawns][1][5] == -1, "Captured pawn did not return to its base")
assert(game.send(:pawn_status_labels, cap, 1) == ["In base A: 4", "In base B: 4"], "Captured pawn did not go back to the base it came from")
capture = history.find { |entry| entry.kind == :capture }
assert(capture&.text == "Alice sent a pawn belonging to Bob back to base B." && capture.value[:captured_base] == 2,
  "Capture did not identify the base to which the pawn returned")
assert(game.send(:displayed_capture, "Alice", "Bob", capture.value) ==
  "Alice: captured a pawn of Bob on track 70; back to base B.", "Capture feedback lost its destination base")

# Gate squares are safe, including the second gates.
safe = game.send(:initial_state, players, game.default_options)
safe[:pawns][1][4] = 0 # Bob, track 66
safe[:pawns][0][4] = 11 # Alice, track 64
safe[:roll] = 2
assert(game.send(:capture_targets, safe, 0, 4, 13).empty?, "A pawn on a second gate square was captured")

# A blockade stops opponents: Bob's two base 1 pawns on track 21.
block = game.send(:initial_state, players, game.default_options)
block[:phase] = :moving
block[:roll] = 4
block[:pawns][1][0] = 7
block[:pawns][1][1] = 7
block[:pawns][0][0] = 18 # Alice on track 19 cannot pass track 21
assert(!game.send(:legal_pawn_indices, block, 0).include?(0), "A blockade did not stop an opponent")
block[:pawns][1][1] = -1
assert(game.send(:legal_pawn_indices, block, 0).include?(0), "A single pawn blocked an opponent")

# In new games a six may cross a blockade, but nothing may land on it.
current = game.new_game_options(game.default_options)
assert(game.options_summary(current) == game.options_summary(game.default_options), "The recorded rule turned a default table into a custom one")
assert(game.options_from_json("{}")["six_passes_blockades"] != true, "An older game received the new blockade rule")
cross = game.send(:initial_state, players, current)
cross[:phase] = :moving
cross[:current_player] = "Alice"
cross[:pawns][1][0] = cross[:pawns][1][1] = 7 # Bob's blockade, track 21
can_move = lambda do |progress, roll, options = current|
  cross[:pawns][0][0] = progress
  cross[:roll] = roll
  cross[:options] = options
  game.send(:legal_pawn_indices, cross, 0).include?(0)
end
(1..5).each { |distance| assert(can_move.(20 - distance, 6), "A six did not cross a blockade #{distance} squares ahead") }
assert(!can_move.(14, 6), "A six landed on a blockade")
(2..5).each { |roll| assert(!can_move.(19, roll), "A #{roll} crossed a blockade") }
assert(!can_move.(18, 6, game.default_options), "An older game let a six cross a blockade")
assert(!can_move.(18, 6, game.options_from_json(JSON.generate(game.default_options))), "A stored older game changed its blockades")
assert(can_move.(18, 6, game.options_from_json(JSON.generate(current))), "The new rule does not survive storage")
assert(game.send(:move_choice_label, cross, 0, 0) == "Alice, track 19; will move to track 25; passes a blockade", "Crossing a blockade is not announced: #{game.send(:move_choice_label, cross, 0, 0)}")
cross[:pawns][1][2] = cross[:pawns][1][3] = 9 # Bob's second blockade, track 23
assert(can_move.(18, 6), "A six did not cross two blockades")
cross[:pawns][1][2] = cross[:pawns][1][3] = 11 # track 25, the landing square
assert(!can_move.(18, 6), "A six crossed one blockade to land on another")
# The bot's danger estimate uses the same rule as legal moves.
cross[:pawns] = [[18] + [-1] * 7, [7, 7, 11] + [-1] * 5, [-1] * 8, [-1] * 8]
assert(game.send(:landing_squares, cross, 0, 6, game.send(:blockade_owners, cross)).include?(24), "The bot ignores a capture over its blockade")
assert(!game.send(:landing_squares, cross, 0, 5, game.send(:blockade_owners, cross)).include?(23), "The bot expects a five to cross its blockade")

# Bob's second gate is on square 66. From 103 he can cross Alice's
# blockade on square 1, but not land on it. The bot must agree on every roll.
wrapped = game.send(:initial_state, players, current)
wrapped[:pawns][0][0, 3] = [0, 0, 4]
wrapped[:pawns][1] = [Game::FINISH_PROGRESS] * 8
wrapped[:pawns][1][4] = 37
walls = game.send(:blockade_owners, wrapped)
(1..6).each do |roll|
  wrapped[:roll] = roll
  legal = game.send(:legal_pawn_indices, wrapped, 1)
  targets = game.send(:landing_squares, wrapped, 1, roll, walls)
  assert(legal == ([1, 6].include?(roll) ? [4] : []), "Bad wraparound move for #{roll}")
  assert(targets == legal.map { (102 + roll) % 104 }, "Bot and legal moves disagree at square 104 for #{roll}")
end
assert(game.send(:capture_targets, wrapped, 1, 4, 43) == [[0, 2]], "Capture after passing the first gate lost its target")
wrapped[:options] = current.merge('blockades' => false)
assert(!game.send(:move_choice_label, wrapped, 1, 4).include?('blockade'), "Disabled blockade was announced")
wrapped[:options] = current
wrapped[:pawns][1][4] = 33
assert(game.send(:legal_pawn_indices, wrapped, 1).empty?, "A six landed on the blockade at the first gate")
wrapped[:pawns][1][4] = 37
wrapped[:pawns][0][2] = -1
wrapped[:phase] = :awaiting_roll
wrapped[:consecutive_sixes] = 2
wrapped[:current_player] = 'Bob'
third = []
game.send(:apply_roll!, wrapped, {'id' => 1, 'value' => '6'}, 'Bob', repository, third)
assert(wrapped[:pawns][1][4] == 37 && third.last.kind == :turn_end, "A third six bypassed the turn penalty")

# The separate base-exit exception is not a pass and must never be announced as one.
wrapped[:roll] = 6
wrapped[:pawns][0][2, 2] = [13, 13] # Alice blocks Bob's first gate, square 14.
wrapped[:pawns][1][0] = -1
assert(game.send(:legal_pawn_indices, wrapped, 1).include?(0), "Blockade prevented entry on the player's own gate")
assert(!game.send(:move_choice_label, wrapped, 1, 0).include?('passes a blockade'), "Entry was called a pass")

# Grouped browsing calls a group on the track a blockade, without counting
# its pawns, and counts groups elsewhere, also across both bases.
grouped = game.send(:initial_state, players.first(2), game.default_options)
grouped[:pawns][0] = [52, 52, 57, 57, 0, 0, 5, -1]
grouped[:pawns][1][0] = 3
labels = game.send(:all_pawn_browse_choices, grouped).map(&:label)
assert(labels == ["Bob, track 17", "Alice, track 53, blockade", "Alice, track 58",
  "Alice, home lane B, square 1 of 6, 2 pawns", "Alice, base B", "Bob, base A, 3 pawns", "Bob, base B, 4 pawns",
  "Alice, finish, 2 pawns"], "Wrong grouped pawn list: #{labels.inspect}")
grouped[:options] = grouped[:options].merge("blockades" => false)
assert(game.send(:all_pawn_browse_choices, grouped).none? { |choice| choice.label.include?("blockade") }, "Disabled blockades are still announced")
assert(game.send(:all_pawn_browse_choices, grouped).map(&:label).include?("Alice, track 53, 2 pawns"), "A group without blockades lost its count")

# Two pawns of one base on the same square are offered once.
same = game.send(:initial_state, players, game.default_options)
same[:phase] = :moving
same[:roll] = 3
same[:pawns][0][0] = 10
same[:pawns][0][1] = 10
assert(game.send(:legal_pawn_indices, same, 0) == [0], "Identical pawns on one square were offered twice")

# Each base covers its own half of the track: base 1's route ends just
# before gate 2, and base 2's route ends just before gate 1.
assert(game.send(:global_track_index, 1, 0, 51) + 1 == 65 && game.send(:global_track_index, 1, 4, 0) + 1 == 66,
  "Bob's base 1 route should end just before his second gate")
assert(game.send(:global_track_index, 1, 4, 51) + 1 == 13, "Bob's base 2 route should end just before his first gate")

# Winning requires all eight pawns.
win = game.send(:initial_state, players.first(2), game.default_options)
win[:current_player] = "Alice"
win[:phase] = :moving
win[:roll] = 1
win[:pawns][0] = [Game::FINISH_PROGRESS] * 7 + [Game::FINISH_PROGRESS - 1]
game.send(:apply_pawn_move_index!, win, "Alice", 0, 7, 950, [])
assert(win[:winner] == "Alice", "Eight finished pawns did not win")
seven = game.send(:initial_state, players.first(2), game.default_options)
seven[:current_player] = "Alice"
seven[:phase] = :moving
seven[:roll] = 1
seven[:pawns][0] = [Game::FINISH_PROGRESS] * 6 + [-1, Game::FINISH_PROGRESS - 1]
game.send(:apply_pawn_move_index!, seven, "Alice", 0, 7, 951, [])
assert(seven[:winner].nil?, "Seven finished pawns ended the game")

# A complete game between bots, with seeded rolls, reaches a winner through
# the ordinary action path and replays to the same position.
rng = Random.new(20261218)
bot_players = %w[Alice Bob Carol]
bot_repo = NewGamesRepository.new(bot_players)
bot_events = []
bot_session = {"options" => JSON.generate(current)}
replay = game.replay(bot_session, bot_events, bot_repo)
steps = 0
until replay.finished?
  steps += 1
  raise "Bot game did not finish" if steps > 20_000
  actor = replay.current_player
  event = if replay.state[:phase] == :awaiting_roll
    { "id" => bot_events.length + 1, "actor" => actor, "action" => "roll", "value" => (rng.rand(6) + 1).to_s }
  else
    choices = game.legal_actions(replay, actor)
    best = choices.max_by { |action| game.bot_action_score(replay, actor, action) }
    status, plan = game.action_for(best, replay, actor)
    raise "bot action rejected: #{status}" if status != :ok
    command = plan.events.first
    { "id" => bot_events.length + 1, "actor" => actor, "action" => command.action, "value" => command.value }
  end
  bot_events << event
  # The live table appends accepted events incrementally; do the same here.
  replay = game.incremental_replay(replay, bot_session, [event], bot_repo)
end
assert(replay.winner && replay.state[:pawns][bot_players.index(replay.winner)].all? { |p| p == Game::FINISH_PROGRESS },
  "Bot game ended without eight finished pawns")
again = game.replay(bot_session, bot_events, bot_repo)
assert(again.winner == replay.winner && again.state[:pawns] == replay.state[:pawns], "Full game replay differs")

# Rules explain the new board.
rules = game.rule_book.sections.flat_map(&:paragraphs).join(" ")
assert(rules.include?("53, 66, 79 and 92"), "Rules do not list the second gates")
assert(rules.include?("104 squares"), "Rules do not give the track length")

puts "PASS ludo_two_gates: start, exits, geometry, captures, safety, blockades, winning, bot game and rules (#{steps} steps)"
