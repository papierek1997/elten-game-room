require_relative '../../support/duck_challenge_native'
require_relative '../../support/new_board_games'
require_relative '../../../games/ludo_two_gates'

# A six may pass a blockade. The real list offers that move by name, Enter
# submits it, and both chosen and automatic moves say what happened.
driver = DuckChallengeNativeDriver.new
game = GameRoomGames::LudoTwoGates.new
players = %w[Alice Bob]
repo = NewGamesRepository.new(players)
options = game.new_game_options(game.default_options)
position = lambda do |pawns, **changes|
  state = game.send(:initial_state, players, options)
  state[:pawns] = pawns
  state.merge!(current_player: 'Alice', **changes)
end
replay_of = lambda do |state, history = [], events = []|
  GameRoomGames::Replay.new(players: players, state: state, board: state[:pawns], winner: nil,
    current_player: state[:current_player], history: history, accepted_events: events)
end
bob = [7, 7] + [-1] * 6 # blockade on track 21
finish = GameRoomGames::Ludo::FINISH_PROGRESS

# Chosen move: one pawn behind the blockade and one in front of it.
state = position.call([[18, 30] + [finish] * 6, bob], phase: :moving, roll: 6)
surface = GameSurfaces::PawnTrackSurface.new(game.surface_spec(replay_of.call(state), 'Alice'))
actions = []
surface.on_action { |action| actions << action.to_h }
control = surface.fields.first
form = driver.form(surface)
assert(form.fields[form.index].equal?(control), 'The move list is not the focused control')
assert(control.options.length == 2, "Unexpected moves: #{control.options.inspect}")
passing = control.options.index { |label| label == 'Alice, track 19; will move to track 25; passes a blockade' }
assert(passing, "The list does not name the passed blockade: #{control.options.inspect}")
assert(control.options.count { |label| label.include?('blockade') } == 1, 'A free move claims to pass a blockade')
(control.index - passing).abs.times { driver.frame(form, driver.tap(control.index > passing ? 0x26 : 0x28)); driver.frame(form) }
assert(control.index == passing, 'Arrow keys did not reach the move')
driver.frame(form, driver.tap(0x0D))
driver.frame(form)
assert(actions.length == 1 && actions.first['pawn'] == '0', "Enter did not submit the selected move once: #{actions.inspect}")

describe = lambda do |history, after, event|
  game.describe_event_for_display(event, repo, replay_of.call(after, history, [event]), 'Bob', surface_state: {'player_labels' => 'names'})
end
history = []
event = {'id' => 1, 'actor' => 'Alice', 'action' => 'move', 'value' => actions.first['pawn']}
assert(game.send(:apply_pawn_move!, state, event, 'Alice', repo, history), 'The submitted move was rejected')
spoken = describe.call(history, state, event)
assert(spoken == ['Alice, from track 19 to track 25. Passed a blockade.'], "Chosen move is announced wrongly: #{spoken.inspect}")
assert(history.first.text.end_with?('Passed a blockade.'), 'The recorded text omits the blockade')
assert(state[:pawns][1] == bob, 'Passing changed the blockade')

# Automatic move: the only legal move is made with the roll.
automatic = lambda do |start, roll|
  state = position.call([[start] + [finish] * 7, bob.dup], phase: :awaiting_roll)
  history = []
  event = {'id' => 1, 'actor' => 'Alice', 'action' => 'roll', 'value' => roll.to_s}
  assert(game.send(:apply_roll!, state, event, 'Alice', repo, history), 'roll rejected')
  describe.call(history, state, event)
end
spoken = automatic.call(18, 6)
assert(spoken == ['Alice rolled 6.', 'Alice, from track 19 to track 25. Passed a blockade.'], "Automatic move hides the blockade: #{spoken.inspect}")
assert(automatic.call(30, 6).none? { |text| text.include?('blockade') }, 'An ordinary automatic move mentions a blockade')
assert(automatic.call(18, 5) == ['Alice rolled 5.', 'Alice: no legal move.'], 'A five passed the blockade')

%w[PL CS ES RU].each do |language|
  catalog = GameRoomLocalization::Catalog.new(File.binread(File.expand_path("../../../locale/#{language}.mo", __dir__)))
  {'%{move}; passes a blockade' => '%{move}', '%{text} Passed a blockade.' => '%{text}'}.each do |message, placeholder|
    translated = catalog.translate(message).to_s
    assert(translated != message && translated.start_with?(placeholder), "#{language}: #{message} is not translated")
  end
end
puts 'PASS two gates: native choice, Enter and speech when a six passes a blockade'
