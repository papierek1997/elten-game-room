require_relative '../../support/deathmatch_settings'
require_relative '../../support/deathmatch_client'
require_relative '../../support/localization'
require_relative '../../../lib/game_surfaces'
require_relative '../../../lib/game_shortcut_bindings'
require_relative '../../../games/deathmatch'
require_relative '../../../lib/game_repository'
require_relative '../../support/deathmatch_rules'

GameRoomTestLocalization.use_language('en')
clock = Struct.new(:now).new(100.0)
driver = DeathmatchClientTest::KeyboardDriver.new(clock)
$native_tutorial_driver = driver
EltenAPI::KeyboardState.reset
driver.snapshot([], [])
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
make_replay = ->(names, mode) { game.replay(DeathmatchRulesTest.session(players: names, options: {'mode' => mode}), [], repository) }
players = %w[Alice Bob Carol Dave Eve Frank Grace Heidi]
replay = make_replay.call(players, 'team')
spec = game.surface_spec(replay, 'Alice')
surface = GameSurfaces::DeathmatchSurface.new(spec)
engine = GameRoomDeathmatch::Engine.new(player_count: 8)
engine.assign_teams(spec.teams)
engine.players.each_with_index do |player, seat|
  player.x, player.y, player.health = 4.0 + seat, 4.0, 100 - seat
end
own, far, near, tied = engine.players.values_at(0, 2, 4, 6)
own.x, own.y, own.health = 10.0, 10.0, 90
far.x, far.y, far.health = 10.0, 22.0, 60
near.x, near.y, near.health = 13.0, 14.0, 25
tied.x, tied.y, tied.health = 7.0, 6.0, 75
texts, calls = [], []
surface.define_singleton_method(:speak) { |text| texts << text }
surface.on_deathmatch_command = ->(command, *args) { calls << [command, *args]; true }
read = lambda do |command = 'team_health', status = '', snapshot = engine.snapshot|
  surface.present(snapshot, status)
  before = Marshal.dump(surface.snapshot)
  texts.clear
  surface.handle_command(command)
  check.call('readout does not mutate the snapshot', before, Marshal.dump(surface.snapshot))
  texts.dup
end
check.call('living allies: distance, stable seat tie, own last, enemies excluded',
  ['Eve 25. Grace 75. Carol 60. You 90.'], read.call)
check.call('repeated readout has the same tie order', ['Eve 25. Grace 75. Carol 60. You 90.'], read.call)
near.x, near.y = 22.0, 22.0
check.call('movement changes order using the current snapshot', ['Grace 75. Carol 60. Eve 25. You 90.'], read.call)
near.health, near.respawn_left = 0, 2.0
check.call('dead ally follows living allies', ['Grace 75. Carol 60. Eve respawning. You 90.'], read.call)
far.health, far.respawn_left = 0, 1.0
tied.health, tied.respawn_left = 0, 1.5
check.call('all allies dead: seat order, own last', ['Carol respawning. Eve respawning. Grace respawning. You 90.'], read.call)
3.times { engine.step(1.0) }
check.call('real respawn re-enters the living readout', true,
  read.call.first.to_s.include?('Eve 100.') && engine.players.values_at(2, 4, 6).all? { |player| player.health > 0 })
own.health, own.respawn_left = 0, 2.0
check.call('own death still reads own zero health last', true, read.call.first.to_s.end_with?('You 0.'))
check.call('H remains the personal health readout', ['0 health.'], read.call('health'))
check.call('local readouts never call HRTF or client commands', [], calls)
check.call('paused connection does not present stale health as current', ['Waiting for the host.'],
  read.call('team_health', 'Waiting for the host.'))
surface.present(nil, '')
texts.clear
surface.handle_command('team_health')
check.call('no snapshot uses the existing wait readout', ['Waiting for the host.'], texts)

[0, 1, 2].each do |seat|
  incomplete = engine.snapshot
  incomplete['p'][seat] = nil
  check.call("missing row at seat #{seat} waits despite matching roster length", ['Waiting for the host.'],
    read.call('team_health', '', incomplete))
end

solo_replay = make_replay.call(%w[Alice Bob], 'team')
surface.update_spec(game.surface_spec(solo_replay, 'Alice'))
check.call('shorter roster waits for a matching snapshot', ['Waiting for the host.'], read.call)
solo_engine = GameRoomDeathmatch::Engine.new(player_count: 2)
solo_engine.players.first.health = 0
check.call('1v1 team contains no ally, only own health', ['You 0.'], read.call('team_health', '', solo_engine.snapshot))

modes = [['team', 'Alice', 'team_health', 'read team health'],
  ['team', 'Observer', 'hrtf', 'toggle 3D sound'],
  ['deathmatch', 'Alice', 'hrtf', 'toggle 3D sound'],
  ['deathmatch', 'Observer', 'hrtf', 'toggle 3D sound']]
modes.each do |mode, viewer, command, label|
  replay = make_replay.call(players, mode)
  shortcuts = game.custom_game_shortcuts(replay, viewer)
  shift_h = shortcuts.select { |entry| entry.key == 'h' && entry.modifiers == [:shift] }
  check.call("#{mode}/#{viewer}: exactly one Shift+H definition", 1, shift_h.length)
  check.call("#{mode}/#{viewer}: Shift+H meaning", [command, label], [shift_h.first.action_name, shift_h.first.label])
  surface = GameSurfaces::DeathmatchSurface.new(game.surface_spec(replay, viewer))
  surface.present(engine.snapshot, '')
  form = GameRoomUI::Form.new(surface.fields, quiet: true)
  form.game_room_background_help_enabled = true
  GameRoomShortcutBindings.bind(form, surface.fields, shortcuts,
    consume: ->(key) { surface.fields.first.key_processed(key) }) do |shortcut|
    surface.handle_command(shortcut.action_name, shortcut.payload || {})
  end
  form.focus
  check.call("#{mode}/#{viewer}: F1 tips match the bound meaning", ["Shift+H, #{label}."],
    GameRoomContextHelp.field_tips(surface.fields.first).select { |tip| tip.start_with?('Shift+H,') })
  form.show_game_room_help
  help = form.game_room_background_help_form.fields.first.text
  check.call("#{mode}/#{viewer}: actual F1 document matches", true, help.include?("Shift+H, #{label}."))
  wrong = command == 'hrtf' ? 'read team health' : 'toggle 3D sound'
  check.call("#{mode}/#{viewer}: no obsolete F1 meaning", false, help.include?("Shift+H, #{wrong}."))
  form.clear_game_room_background_help
  form.focus
  driver.frame(form)
  commands = []
  surface.on_deathmatch_command = ->(name, *_args) { commands << name; :on }
  SpeechOutput.reset
  driver.frame(form, [[0x10, true, driver.state([0x10])], [0x48, true, driver.state([0x10, 0x48])]], held: [0x10, 0x48])
  pressed = surface.input(form)
  driver.frame(form, [[0x48, false], [0x10, false]])
  check.call("#{mode}/#{viewer}: native chord dispatch", command == 'hrtf' ? ['hrtf'] : [], commands)
  spoken = SpeechOutput.calls.map(&:first)
  check.call("#{mode}/#{viewer}: native chord speech", true,
    command == 'hrtf' ? spoken == ['3D sound on.'] : spoken.one? && spoken.first.end_with?('You 0.') && spoken.first.include?('Carol 100.'))
  check.call("#{mode}/#{viewer}: Shift chord does not reload", [], pressed[:commands] + surface.input(form)[:commands])
  unless command == 'team_health'
    SpeechOutput.reset
    check.call("#{mode}/#{viewer}: direct team readout refused", false, surface.handle_command('team_health'))
    check.call("#{mode}/#{viewer}: direct team readout reveals nothing", [], SpeechOutput.calls)
  end
end
check.call('reserved H description includes team health', true,
  GameRoomDeathmatch::Preferences::RESERVED.fetch(0x48).include?('team health'))
raise failures.join("\n") unless failures.empty?
