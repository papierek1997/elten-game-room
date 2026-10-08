require_relative '../../support/deathmatch_keyboard'
require_relative '../../../games/deathmatch'
require EltenTestHost.file('src/ui/controls/grid_box.rb')
GridBox = EltenAPI::Controls::GridBox
require_relative '../../../lib/game_surfaces'
require_relative '../../../lib/game_shortcut_bindings'
require_relative '../../../lib/context_help'
require_relative '../../../lib/game_layout'
require_relative '../../support/deathmatch_rules'
require_relative '../../../lib/game_repository'

game = GameRoomGames::Deathmatch.new
repository = GameRepository.new(nil, transport: DeathmatchRulesTest::Transport.new)
session = DeathmatchRulesTest.session(options: {'mode' => 'lms'})
replay = game.replay(session, [], repository)
clock = Struct.new(:now).new(100.0)
driver = DeathmatchClientTest::KeyboardDriver.new(clock)
$native_tutorial_driver = driver
EltenAPI::KeyboardState.reset
surface = GameSurfaces::DeathmatchSurface.new(game.surface_spec(replay, 'Alice'))
surface.fields.first.instance_variable_set(:@clock, -> { clock.now })
form = GameRoomUI::Form.new(surface.fields, quiet: true)
form.extend(GameRoomLayout::ShortcutFormBehavior)
shortcuts = game.custom_game_shortcuts(replay, 'Alice')
GameRoomShortcutBindings.bind(form, surface.fields, shortcuts, consume: ->(_key) {}) do |shortcut|
  surface.handle_command(shortcut.action_name, shortcut.payload || {})
end
form.focus
engine = GameRoomDeathmatch::Engine.new(player_count: 2)
engine.players[0].x, engine.players[0].y = 4, 4
engine.players[1].x, engine.players[1].y = 4, 8
surface.present(engine.snapshot, '')
tap = ->(code, modifiers = []) do
  SpeechOutput.reset
  keys = modifiers + [code]
  driver.frame(form, modifiers.map { |key| [key, true, driver.state([key])] } +
    [[code, true, driver.state(keys)]], held: keys)
  driver.frame(form, [[code, false]] + modifiers.reverse.map { |key| [key, false] })
  SpeechOutput.calls.map(&:first)
end
assert(tap.call(0x48) == ['100 health. Lives left: 3.'], 'Actual H did not read health then lives')
scores = tap.call(0x53, [0x10])
assert(scores == ['Alice: 0 rounds won, 3 lives left. Bob: 0 rounds won, 3 lives left.'], "Actual Shift+S did not read rounds/lives: #{scores.inspect}")
assert(shortcuts.find { |s| s.key == 'h' && s.modifiers.empty? }.label == 'read health and lives', 'Wrong LMS H help')
assert(shortcuts.find { |s| s.key == 's' }.label == 'read rounds won and lives left', 'Wrong LMS Shift+S help')
assert(game.custom_game_shortcuts(replay, 'Watcher').none? { |s| s.key == 'h' && s.modifiers.empty? }, 'Observer got player health shortcut')

out = game.replay(session, (1..3).map { |i| DeathmatchRulesTest.event('dm_kill', "#{i}:1:0", id: i) }, repository)
surface.update_spec(game.surface_spec(out, 'Alice'))
surface.present(engine.snapshot, '')
assert(!surface.input_selected?(form), 'Accepted elimination still accepts input with an older live snapshot')
assert(tap.call(0x48) == ['0 health. Lives left: 0.'], 'Eliminated player read stale live health')
assert(tap.call(0x53, [0x10]).first.include?('Alice: 0 rounds won, 0 lives left.'), 'Out player lost score readouts')

other = GameSurfaces::DeathmatchSurface.new(game.surface_spec(out, 'Bob'))
other.fields.first.instance_variable_set(:@clock, -> { clock.now })
other.present(engine.snapshot, '')
SpeechOutput.reset
other.handle_command('targets')
assert(SpeechOutput.calls.map(&:first) == ['No living opponents nearby.'], 'Locator targets an accepted eliminated seat from stale snapshot')

surface.update_spec(game.surface_spec(replay, 'Alice'))
surface.present(engine.snapshot, '')
surface.handle_command('targets')
assert(surface.instance_variable_get(:@locator_ready_at), 'Locator fixture did not arm')
next_round = game.replay(session, out.accepted_events + [DeathmatchRulesTest.event('dm_round_end', '1:3', id: 4),
  DeathmatchRulesTest.event('dm_round_start', '2:3', id: 5)], repository)
surface.update_spec(game.surface_spec(next_round, 'Alice'))
assert(surface.snapshot.nil? && surface.instance_variable_get(:@locator_ready_at).nil?, 'Reused surface retained old-round snapshot/locator cooldown')
surface.present(GameRoomDeathmatch::Engine.new(player_count: 2).snapshot, '')
assert(tap.call(0x48) == ['100 health. Lives left: 3.'], 'Reused surface did not expose fresh round health/lives')
puts 'PASS native H/Shift+S, dynamic help, eliminated readouts, stale-snapshot input/locator guard and reused round surface reset'
