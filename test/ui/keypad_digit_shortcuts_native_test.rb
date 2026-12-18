require_relative '../support/duck_challenge_native'
require_relative '../support/assertions'
require_relative '../support/private_simulation'
require_relative '../../lib/game_layout'
require_relative '../../lib/game_shortcut_bindings'
require_relative '../../games/ludo_two_gates'
include GameRoomTest::Assertions

# Digit shortcuts accept the keypad through the native form, exactly once.
# Chat typing and keys the game does not use keep their ordinary behaviour.
driver = DuckChallengeNativeDriver.new
[GameRoomGames::Ludo.new, GameRoomGames::LudoTwoGates.new].each do |game|
  environment = GameRoomTest::PrivateSimulation.new_game(game: game, players: %w[Alice Bob Carol], seed: 5)
  replay = environment.replay
  %w[Alice Observer].each do |viewer|
    layout = GameRoomLayout::Screen.new(view_spec: game.game_view_spec(replay, viewer), user_items: %w[Alice Bob Carol], history_items: [])
    shortcuts = game.game_shortcuts(replay, viewer)
    observed = []
    GameRoomShortcutBindings.bind(layout.form, layout.shortcut_fields, shortcuts,
      consume: ->(_key) { EltenAPI::KeyboardState.clear_current_frame }) { |key| observed << key.message }
    layout.form.index = layout.form.fields.index(layout.shortcut_fields.first)
    press = lambda do |code, character, modifiers: []|
      observed.clear
      driver.frame(layout.form, driver.tap(code, modifiers: modifiers), characters: character)
      driver.frame(layout.form)
      observed.dup
    end
    %w[1 2 3].each do |digit|
      expected = [shortcuts.find { |key| key.key == digit && key.modifiers.empty? }.message]
      assert_equal(expected, press.call(0x30 + digit.to_i, digit), "#{game.id}/#{viewer}: top-row #{digit}")
      assert_equal(expected, press.call(0x60 + digit.to_i, digit), "#{game.id}/#{viewer}: keypad #{digit}")
    end
    assert_equal([], press.call(0x64, '4'), "#{game.id}: keypad 4 ran without a fourth player")
    assert_equal([], press.call(0x61, '', modifiers: [0x11]), "#{game.id}: Ctrl+keypad 1 ran the plain shortcut")
    layout.chat.set_text('Room ')
    layout.form.index = layout.form.fields.index(layout.chat)
    layout.chat.index = layout.chat.check = layout.chat.text.length
    assert_equal([], press.call(0x62, '2'), "#{game.id}: keypad digit stole chat typing")
    assert_equal('Room 2', layout.chat.text, "#{game.id}: chat lost a keypad digit")
  end
end
puts 'PASS keypad digit shortcuts: players, spectators, modifiers, unused digits and chat'
