# encoding: UTF-8
require_relative '../../support/duck_challenge_native'
require_relative '../../support/new_board_games'
require_relative '../../../games/ludo_two_gates'

# The move list names whose pawn a capture sends back, position readouts call
# a group on the track a blockade instead of counting it, and the two-gate
# bases are lettered. Checked through the real move list in both games.
driver = DuckChallengeNativeDriver.new
finish = GameRoomGames::Ludo::FINISH_PROGRESS
players = %w[Alice Bob Carol]

def ludo_position(game, players, pawns, options = {}, **changes)
  state = game.send(:initial_state, players, game.new_game_options(game.default_options).merge(options))
  state[:pawns] = pawns
  state.merge!(current_player: players.first, **changes)
end

def ludo_replay(players, state)
  GameRoomGames::Replay.new(players: players, state: state, board: state[:pawns], winner: nil,
    current_player: state[:current_player], history: [], accepted_events: [])
end

def ludo_move_list(driver, game, players, state)
  surface = GameSurfaces::PawnTrackSurface.new(game.surface_spec(ludo_replay(players, state), players.first))
  actions = []
  surface.on_action { |action| actions << action.to_h }
  form = driver.form(surface)
  control = surface.fields.first
  assert(form.fields[form.index].equal?(control), "#{game.id}: the move list is not focused")
  [form, control, actions]
end

# Pawns of one owner standing on a shared square, taken from whichever of
# the owner's bases reaches that square before turning home.
def ludo_pawns_on(game, owner, square, count)
  size = game.send(:pawns_per_player)
  first = (0...size).step(GameRoomGames::Ludo::PAWNS_PER_BASE).find do |pawn|
    (square - game.send(:global_track_index, owner, pawn, 0)) % game.send(:outer_length) < GameRoomGames::Ludo::LAP_LENGTH
  end
  progress = (square - game.send(:global_track_index, owner, first, 0)) % game.send(:outer_length)
  Array.new(size) { |pawn| pawn.between?(first, first + count - 1) ? progress : -1 }
end

def ludo_shortcut(game, players, state, key, modifiers = [])
  game.game_shortcuts(ludo_replay(players, state), players.first).find { |s| s.key == key && s.modifiers == modifiers }
end

[GameRoomGames::Ludo.new, GameRoomGames::LudoTwoGates.new].each do |game|
  size = game.send(:pawns_per_player)
  home = [finish] * (size - 2)
  # Bob's single pawn stands two squares ahead of Alice's first pawn.
  bob_square = game.send(:global_track_index, 0, 0, 12)
  bob = ludo_pawns_on(game, 1, bob_square, 1)
  state = ludo_position(game, players, [[10, 30] + home, bob, [-1] * size], phase: :moving, roll: 2)
  form, control, actions = ludo_move_list(driver, game, players, state)
  capture = control.options.index { |label| label.end_with?('; captures a pawn of Bob') }
  assert(capture, "#{game.id}: the capture does not name Bob: #{control.options.inspect}")
  assert(control.options.count { |label| label.include?('captures') } == 1, "#{game.id}: a free move claims a capture")
  (control.index - capture).abs.times { driver.frame(form, driver.tap(control.index > capture ? 0x26 : 0x28)); driver.frame(form) }
  driver.frame(form, driver.tap(0x0D))
  driver.frame(form)
  assert(actions.length == 1 && actions.first['pawn'] == '0', "#{game.id}: Enter did not submit the capture once: #{actions.inspect}")

  game.board_presentation_preferences = {'player_labels' => 'colours'}
  label = game.send(:move_choice_label, state, 0, 0)
  assert(label.end_with?('; captures a pawn of blue'), "#{game.id}: colour labels do not name the owner: #{label}")
  game.board_presentation_preferences = {'player_labels' => 'names'}

  # Without blockades one landing can hit Bob twice and Carol once; owners
  # follow the seating order.
  open = ludo_position(game, players, [[10, 30] + home, ludo_pawns_on(game, 1, bob_square, 2),
    ludo_pawns_on(game, 2, bob_square, 1)], {'blockades' => false}, phase: :moving, roll: 2)
  label = game.send(:move_choice_label, open, 0, 0)
  assert(label.end_with?('; captures 2 pawns of Bob, 1 pawn of Carol'), "#{game.id}: several owners are not named: #{label}")

  # Readouts name a track group a blockade, without its number of pawns.
  wall = ludo_position(game, players, [[10, 10] + [-1] * (size - 2), bob, [-1] * size])
  own = ludo_shortcut(game, players, wall, 'p').message
  assert(own.include?('track 11, blockade') && !own.include?('2 pawns'), "#{game.id}: P counts the blockade: #{own}")
  browse = ludo_shortcut(game, players, wall, 'v', [:shift]).choices.map(&:label)
  assert(browse.include?('Alice, track 11, blockade'), "#{game.id}: Shift+V counts the blockade: #{browse.inspect}")
  others = GameRoomGames::Replay.new(players: players, state: wall, board: wall[:pawns], winner: nil,
    current_player: 'Alice', history: [], accepted_events: [])
  opponents = game.game_shortcuts(others, 'Bob').find { |s| s.key == 'p' && s.modifiers == [:shift] }.message
  assert(opponents.include?('Alice: ') && opponents.include?('track 11, blockade'), "#{game.id}: Shift+P counts the blockade: #{opponents}")
  wall[:options] = wall[:options].merge('blockades' => false)
  own = ludo_shortcut(game, players, wall, 'p').message
  assert(own.include?('track 11, 2 pawns') && !own.include?('blockade'), "#{game.id}: a group without blockades: #{own}")
end

# Two gates: both bases, their home lanes and the return after a capture use
# letters, including in the real list of exits.
gates = GameRoomGames::LudoTwoGates.new
start = ludo_position(gates, players, Array.new(3) { [-1] * 8 }, phase: :moving, roll: 6)
_form, control, _actions = ludo_move_list(driver, gates, players, start)
assert(control.options == ['Alice, base A; will move to track 1; safe field', 'Alice, base B; will move to track 53; safe field'],
  "Exits do not name the lettered bases: #{control.options.inspect}")
assert(ludo_shortcut(gates, players, start, 'p').message == 'Alice: In base A: 4; In base B: 4.', 'P does not letter the bases')
assert(gates.send(:progress_label, 0, 4, 52) == 'home lane A, square 1 of 6', 'Home lanes are not lettered')

catalogs = %w[PL CS ES RU].to_h do |language|
  [language, GameRoomLocalization::Catalog.new(File.binread(File.expand_path("../../../locale/#{language}.mo", __dir__)))]
end
catalogs.each do |language, catalog|
  single = catalog.translate('%{move}; captures a pawn of %{player}').to_s
  several = catalog.translate('%{move}; captures %{pawns}').to_s
  assert(single.start_with?('%{move}') && single.include?('%{player}') && single != '%{move}; captures a pawn of %{player}',
    "#{language}: the single capture is not translated")
  assert(several.start_with?('%{move}') && several.include?('%{pawns}') && several != '%{move}; captures %{pawns}',
    "#{language}: several captures are not translated")
  [1, 2, 5].each do |count|
    owned = catalog.translate('%{count} pawn of %{player}', count: count).to_s
    assert(owned.include?('%{count}') && owned.include?('%{player}') && !owned.include?(' of %{player}'),
      "#{language}: #{count} captured pawns are not translated")
  end
end
assert(catalogs['PL'].translate('%{move}; captures a pawn of %{player}') % {move: 'ruch', player: 'Bob'} == 'ruch; zbije pionek gracza Bob',
  'Polish capture wording changed')
assert(catalogs['PL'].translate('%{count} pawn of %{player}', count: 2) % {count: 2, player: 'Bob'} == '2 pionki gracza Bob',
  'Polish plural is wrong')
assert(catalogs['RU'].translate('B', context: 'Ludo base') == 'Б', 'Russian base B is not lettered in Cyrillic')
assert(catalogs['PL'].translate('B', context: 'Ludo base') == 'B', 'Polish base B changed')

puts 'PASS Ludo readouts: named captures in the native move list, blockades without counts and lettered gates in both games'
