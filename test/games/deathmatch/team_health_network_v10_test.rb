require_relative '../../support/deathmatch_settings'
require_relative '../../support/deathmatch_keyboard'
require_relative '../../../lib/game_surfaces'
require_relative '../../../games/deathmatch'
require_relative '../../support/localization'

GameRoomTestLocalization.use_language('en')

h = DeathmatchClientTest::Harness.new(native: true, players: %w[Alice Bob Carol Dave Eve Frank Grace Heidi],
  viewers: %w[Alice Bob], options: {'mode' => 'team'},
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.replay.state[:teams] = [0, 0, 1, 1, 0, 1, 0, 1]
  h.refresh
  h.advance(100)
  host, guest = h.clients.values_at('Alice', 'Bob')
  engine = host.engine
  engine.players.each_with_index do |player, seat|
    player.x, player.y, player.health = 4.0 + seat * 2, 4.0, 100 - seat
  end
  engine.players[6].health, engine.players[6].respawn_left = 0, 8.0
  h.advance(5)
  expected = engine.snapshot['p'].map { |row| row.values_at(0, 1, 3) }
  actual = guest.snapshot['p'].map { |row| row.values_at(0, 1, 3) }
  assert(actual == expected, "Guest does not receive every player's position and health: #{actual.inspect}")
  assert(h.surfaces.fetch('Bob').snapshot['p'] == guest.snapshot['p'], 'Guest presentation lost the received health rows')
  assert(engine.teams == [0, 0, 1, 1, 0, 1, 0, 1], 'Native health probe did not run in team mode')
  assert(guest.engine.nil?, 'Health probe accidentally read a guest-side Engine')
  puts 'PASS native EventChannel: full roster positions, health and dead state already reach the guest surface without new traffic'

  driver = DeathmatchClientTest::KeyboardDriver.new(h)
  $native_tutorial_driver = driver
  EltenAPI::KeyboardState.reset
  driver.snapshot([], [])
  game = GameRoomGames::Deathmatch.new
  surface = GameSurfaces::DeathmatchSurface.new(game.surface_spec(h.replay, 'Bob'))
  form = GameRoomUI::Form.new(surface.fields, quiet: true)
  form.focus
  guest.attach_view(form, surface)
  h.advance(5)
  shortcut = game.custom_game_shortcuts(h.replay, 'Bob').find { |item| item.key == 'h' && item.modifiers == [:shift] }
  toggles = 0
  h.audios.fetch('Bob').define_singleton_method(:toggle_hrtf) { toggles += 1; :on }
  traffic = lambda do
    [h.native_bus.sessions.transform_values { |session| [session.sent.length, session.instance_variable_get(:@reliable_sent).to_a.length] },
      h.clients.transform_values { |client| [client.instance_variable_get(:@sequence), client.instance_variable_get(:@event_sequence)] }]
  end
  read = lambda do |expected_text|
    before = traffic.call
    state = Marshal.dump(guest.snapshot)
    SpeechOutput.reset
    assert(surface.handle_command(shortcut.action_name, shortcut.payload || {}), 'Guest refused its Shift+H command')
    assert(SpeechOutput.calls.map(&:first) == [expected_text], "Guest health readout differs: #{SpeechOutput.calls.inspect}")
    assert(traffic.call == before, 'Reading health sent or queued a packet')
    assert(Marshal.dump(guest.snapshot) == state && toggles == 0, 'Team health changed the snapshot or toggled HRTF')
  end
  read.call('Alice 100. Eve 96. Grace respawning. You 99.')
  engine.players[0].x, engine.players[0].health = 28.0, 37
  read.call('Alice 100. Eve 96. Grace respawning. You 99.')
  h.advance(10)
  read.call('Eve 96. Alice 37. Grace respawning. You 99.')
  engine.players[4].health, engine.players[4].respawn_left = 0, 4.0
  h.advance(10)
  read.call('Alice 37. Eve respawning. Grace respawning. You 99.')
  engine.players[4].respawn_left = 0.01
  h.advance(10)
  assert(engine.players[4].health == 100, 'Guest respawn scenario did not execute Engine respawn')
  read.call('Alice 37. Eve 100. Grace respawning. You 99.')
  puts 'PASS non-host Shift+H consumes only received snapshots: movement, health change, death and respawn; no HRTF or network operation'
ensure
  h.close
end
