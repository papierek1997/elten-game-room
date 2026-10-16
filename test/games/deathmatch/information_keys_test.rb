require_relative '../../support/deathmatch_settings'
require_relative '../../support/deathmatch_client'
require_relative '../../support/localization'
require_relative '../../../lib/game_surfaces'
require_relative '../../../lib/game_shortcut_bindings'
require_relative '../../../lib/game_repository'
require_relative '../../support/deathmatch_rules'

failures = []
check = lambda do |label, expected, actual|
  if expected == actual
    puts "PASS #{label}"
  else
    failures << "#{label}: expected #{expected.inspect}, got #{actual.inspect}"
  end
end
game = GameRoomGames::Deathmatch.new
repository = GameRepository.new(nil, transport: DeathmatchRulesTest::Transport.new)
replay = game.replay(DeathmatchRulesTest.session(players: %w[Alice Bob]), [], repository)
clock = Struct.new(:now).new(100.0)
driver = DeathmatchClientTest::KeyboardDriver.new(clock)
$native_tutorial_driver = driver
EltenAPI::KeyboardState.reset
driver.snapshot([], [])

%w[en pl fallback].each do |language|
  GameRoomTestLocalization.use_language(language)
  surface = GameSurfaces::DeathmatchSurface.new(game.surface_spec(replay, 'Alice'))
  engine = GameRoomDeathmatch::Engine.new(player_count: 2)
  snapshot = engine.snapshot
  row = snapshot['p'].first
  row[4], row[12] = 30, 0
  texts, calls = [], []
  surface.define_singleton_method(:speak) { |text| texts << text }
  surface.on_deathmatch_command = ->(command, *args) { calls << [command, *args]; false }
  {0 => 'magazynków', 1 => 'magazynek', 2 => 'magazynki', 5 => 'magazynków', 12 => 'magazynków', 22 => 'magazynki'}.each do |clips, noun|
    row[13] = clips
    surface.present(snapshot, '')
    texts.clear
    surface.handle_command('ammo')
    expected = language == 'pl' ? "Amunicja 30, #{clips} #{noun}." : "30 ammunition, #{clips} #{clips == 1 ? 'magazine' : 'magazines'}."
    check.call("#{language}: X with #{clips} magazines excludes weapon name", [expected], texts)
  end
  texts.clear
  surface.handle_command('weapon')
  check.call("#{language}: weapon command speaks only the name", ['MK-14'], texts)
  check.call("#{language}: readouts do not request client/audio commands", [], calls)
  row[4], row[12], row[13] = -1, 4, -1
  surface.present(snapshot, '')
  texts.clear
  surface.handle_command('ammo')
  check.call("#{language}: X for melee excludes weapon and sentinel", [language == 'pl' ? 'Bez amunicji.' : 'No ammunition required.'], texts)
  texts.clear
  surface.handle_command('weapon')
  check.call("#{language}: melee name is localized", [language == 'pl' ? 'Pięści' : 'Fists'], texts)

  shortcuts = game.custom_game_shortcuts(replay, 'Alice')
  keys = shortcuts.select { |item| item.key == 'x' }
  check.call("#{language}: distinct X and Shift+X bindings", [[[], 'ammo'], [[:shift], 'weapon']], keys.map { |item| [item.modifiers, item.action_name] })
  chat = EditBox.new('Chat')
  form = GameRoomUI::Form.new(surface.fields + [chat], quiet: true)
  GameRoomShortcutBindings.bind(form, surface.fields, shortcuts,
    consume: ->(key) { surface.fields.first.key_processed(key) }) do |shortcut|
    surface.handle_command(shortcut.action_name, shortcut.payload || {})
  end
  form.focus
  driver.frame(form)
  [[], [0x10]].each do |modifiers|
    texts.clear
    events = modifiers.map { |code| [code, true, driver.state([code])] } +
      [[0x58, true, driver.state(modifiers + [0x58])]]
    driver.frame(form, events, held: modifiers + [0x58])
    expected = if modifiers.empty?
      language == 'pl' ? 'Bez amunicji.' : 'No ammunition required.'
    else
      language == 'pl' ? 'Pięści' : 'Fists'
    end
    check.call("#{language}: native #{modifiers.empty? ? 'X' : 'Shift+X'} dispatches exactly once", [expected], texts)
    check.call("#{language}: informational key does not reload or fire", [], surface.input(form)[:commands])
    driver.frame(form, [[0x58, false]] + modifiers.reverse.map { |code| [code, false] })
    check.call("#{language}: releasing informational key does not reload or fire", [], surface.input(form)[:commands])
    driver.frame(form)
  end
  tips = GameRoomContextHelp.field_tips(surface.fields.first)
  expected_tips = language == 'pl' ? ['X, odczytaj amunicję i magazynki.', 'Shift+X, odczytaj nazwę broni.'] :
    ['X, read ammunition and magazines.', 'Shift+X, read weapon name.']
  check.call("#{language}: dynamic help matches both bindings", expected_tips, tips.select { |tip| tip.start_with?('X,', 'Shift+X,') })
  calls.clear
  driver.frame(form, [[0x47, true, driver.state([0x47])]], held: [0x47])
  check.call("#{language}: G reads experience once", [['progression']], calls)
  driver.frame(form, [[0x47, false]])
  calls.clear
  driver.frame(form, [[0x11, true, driver.state([0x11])], [0x47, true, driver.state([0x11, 0x47])]], held: [0x11, 0x47])
  check.call("#{language}: old Ctrl+G is absent", [], calls)
  driver.frame(form, [[0x47, false], [0x11, false]])
  form.index = form.fields.length - 1
  form.focus
  driver.frame(form, [[0x47, true, driver.state([0x47])]], held: [0x47])
  check.call("#{language}: chat G does not trigger experience", [], calls)
  driver.frame(form, [[0x47, false]])
end
GameRoomTestLocalization.use_language('en')
check.call('observers do not gain personal readouts', [], game.custom_game_shortcuts(replay, 'Observer').select { |item| item.key == 'x' })
check.call('X cannot be reassigned to a realtime action', true,
  GameRoomDeathmatch::Preferences::ACTIONS.keys.none? { |action| GameRoomDeathmatch::Preferences.valid_key?(action, 0x58) })
check.call('G cannot be reassigned to a realtime action', true,
  GameRoomDeathmatch::Preferences::ACTIONS.keys.none? { |action| GameRoomDeathmatch::Preferences.valid_key?(action, 0x47) })
abort failures.join("\n") unless failures.empty?
puts 'PASS ammunition plural forms, standalone weapon names, native modifier dispatch and shared help'
