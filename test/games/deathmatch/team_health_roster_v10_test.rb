require_relative '../../support/deathmatch_settings'
require_relative '../../support/deathmatch_keyboard'
require_relative '../../../lib/game_surfaces'
require_relative '../../../games/deathmatch'
require_relative '../../support/localization'

GameRoomTestLocalization.use_language('en')
h = DeathmatchClientTest::Harness.new(native: true, players: %w[Alice Bob Carol Dave],
  viewers: %w[Alice Bob Carol Dave Eve Frank], options: {'mode' => 'team'},
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.replay.state[:teams] = [0, 1, 0, 1]
  h.refresh
  h.advance(100)
  driver = DeathmatchClientTest::KeyboardDriver.new(h)
  $native_tutorial_driver = driver
  EltenAPI::KeyboardState.reset
  driver.snapshot([], [])
  game = GameRoomGames::Deathmatch.new
  surfaces, forms = {}, {}
  %w[Alice Carol].each do |name|
    surfaces[name] = GameSurfaces::DeathmatchSurface.new(game.surface_spec(h.replay, name))
    forms[name] = GameRoomUI::Form.new(surfaces[name].fields, quiet: true)
    h.clients.fetch(name).attach_view(forms[name], surfaces[name])
  end
  host = h.clients.fetch('Alice')
  host.engine.players[0].x, host.engine.players[0].y = 10.0, 10.0
  host.engine.players[2].x, host.engine.players[2].y = 20.0, 10.0
  h.advance(5)
  read = lambda do |name, expected|
    surface = surfaces.fetch(name)
    shortcut = game.custom_game_shortcuts(h.replay, name).find { |entry| entry.key == 'h' && entry.modifiers == [:shift] }
    snapshot = Marshal.dump(surface.snapshot)
    SpeechOutput.reset
    assert(surface.handle_command(shortcut.action_name, shortcut.payload || {}), "#{name} refused Shift+H")
    assert(SpeechOutput.calls.map(&:first) == [expected], "#{name} team health differs: #{SpeechOutput.calls.inspect}")
    assert(Marshal.dump(surface.snapshot) == snapshot, "#{name} readout mutated the snapshot")
  end
  read.call('Alice', 'Carol 100. You 100.')
  read.call('Carol', 'Alice 100. You 100.')
  puts 'PASS real host and guest read the original four-player team roster'

  h.replay.players.concat(%w[Eve Frank])
  h.replay.state[:scores].concat([0, 0])
  h.replay.state[:deaths].concat([0, 0])
  h.replay.state[:teams] = [0, 1, 0, 1, 0, 1]
  h.refresh
  surfaces.each do |name, surface|
    spec = game.surface_spec(h.replay, name)
    assert(surface.reusable_for?(spec), "#{name} late join must reuse the existing surface")
    surface.update_spec(spec)
    h.clients.fetch(name).attach_view(forms.fetch(name), surface)
  end
  assert(host.snapshot['p'].length == 6, 'Host Client did not append the two late joiners')
  assert(surfaces.fetch('Alice').snapshot['p'].length == 4, 'Probe missed update_spec before the next presentation')
  assert(surfaces.fetch('Carol').snapshot.nil?, 'Guest did not invalidate the previous roster snapshot')
  read.call('Alice', 'Waiting for the host.')
  read.call('Carol', 'Waiting for the host.')
  puts 'PASS Shift+H between update_spec and present waits safely on host and guest'

  host.engine.players[4].x, host.engine.players[4].y = 12.0, 10.0
  h.advance(1, names: ['Alice'])
  assert(surfaces.fetch('Alice').snapshot['p'].length == 6, 'Next host frame did not present the new roster')
  read.call('Alice', 'Eve 100. Carol 100. You 100.')
  h.advance(10)
  assert(surfaces.fetch('Carol').snapshot['p'].length == 6, 'Guest did not receive the complete new roster')
  read.call('Carol', 'Eve 100. Alice 100. You 100.')
  puts 'PASS next host frame and subsequent guest snapshot include the new ally in distance order'
ensure
  h.close
end
