require_relative '../../support/background_help_native'
require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'
module GameSurfaces; module ActionEmitter; end; end
require_relative '../../../lib/game_surfaces/deathmatch_surface'

h = DeathmatchClientTest::Harness.new(native: true, viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(100)
  driver = DeathmatchClientTest::KeyboardDriver.new(h)
  $native_tutorial_driver = driver
  EltenAPI::KeyboardState.reset
  spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
    viewer: 1, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  surface.fields.first.instance_variable_set(:@clock, -> { h.now })
  form = GameRoomUI::Form.new(surface.fields, quiet: true)
  form.focus
  bob = h.clients['Bob']
  bob.attach_view(form, surface)
  step = ->(events = [], held = []) do
    driver.frame(form, events, held: held)
    h.native_bus.finish
    h.clients['Alice'].frame
  end
  tap = ->(key, mods = []) do
    mods.map { |code| [code, true, driver.state([code])] } +
      [[key, true, driver.state(mods + [key])], [key, false]] + mods.reverse.map { |code| [code, false] }
  end
  5.times { step.call }
  engine = h.clients['Alice'].engine
  [[0x4A, [], -5], [0x4C, [], 5], [0x25, [], -5], [0x27, [], 5],
   [0x55, [], -45], [0x4F, [], 45], [0x55, [0x10], -90], [0x4F, [0x10], 90],
   [0x51, [], -90], [0x45, [], 90]].each do |key, mods, degrees|
    before = engine.players[1].angle
    step.call(tap.call(key, mods))
    6.times { step.call }
    assert(engine.players[1].angle == (before + degrees) % 360, 'Native guest turn was lost or duplicated by transport')
  end
  assert(bob.instance_variable_get(:@event_sequence) == 0, 'Keyboard turns created a reliable FIFO backlog')
  engine.players[0].x, engine.players[0].y = 5, 2
  engine.players[1].x, engine.players[1].y, engine.players[1].angle = 2, 2, 0
  bob.instance_variable_set(:@next_send, h.now + 0.04)
  step.call(tap.call(0x45) + tap.call(0x4B))
  6.times { step.call }
  assert(engine.players[1].angle == 90 && engine.players[1].ammo == 49 && engine.players[0].health == 93,
    'Same-frame guest E/K shot did not use the new heading before the movement packet')
  [0xA2, 0xA3].each do |key|
    20.times { step.call }
    before = engine.players[1].ammo
    step.call(tap.call(key))
    6.times { step.call }
    assert(engine.players[1].ammo == before - 1, 'Guest Ctrl tap did not fire exactly once')
  end
  puts 'PASS native guest keyboard -> actual EventChannel -> real Engine: all angle bindings, shot ordering and both Ctrl keys'
ensure
  h.close
end
