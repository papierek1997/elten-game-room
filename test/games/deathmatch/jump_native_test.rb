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
  chat = EditBox.new('Chat', text: 'Draft', quiet: true)
  form = GameRoomUI::Form.new(surface.fields + [chat], quiet: true)
  form.focus
  guest = h.clients['Bob']
  guest.attach_view(form, surface)
  step = ->(events = [], held = []) do
    driver.frame(form, events, held: held)
    h.native_bus.finish
    h.clients['Alice'].frame
  end
  tap = ->(key, modifiers = []) do
    modifiers.map { |code| [code, true, driver.state([code])] } +
      [[key, true, driver.state(modifiers + [key])], [key, false]] + modifiers.reverse.map { |code| [code, false] }
  end
  5.times { step.call }
  engine = h.clients['Alice'].engine
  bob = engine.players[1]
  guest.instance_variable_set(:@next_send, h.now + 0.04)
  step.call(tap.call(0x20))
  6.times { step.call }
  assert(bob.jump_left > 0 && bob.ammo == 50, 'Native off-cadence Space tap did not jump without firing')
  60.times { step.call }
  step.call([[0x20, true, driver.state([0x20])]], [0x20])
  75.times { step.call([], [0x20]) }
  assert(bob.jump_left.zero? && guest.instance_variable_get(:@event_sequence) == 2, 'Holding Space automatically jumped again after cooldown')
  step.call([[0x20, false]])
  step.call(tap.call(0x20))
  6.times { step.call }
  assert(bob.jump_left > 0 && guest.instance_variable_get(:@event_sequence) == 3, 'Releasing Space did not allow a new jump')
  60.times { step.call }
  [0x10, 0x12].each do |modifier|
    step.call(tap.call(0x20, [modifier]))
    5.times { step.call }
  end
  assert(bob.jump_left.zero? && guest.instance_variable_get(:@event_sequence) == 3, 'Modified Space became a gameplay jump')
  step.call(tap.call(0x09))
  assert(form.fields[form.index].equal?(chat), 'Native Tab did not focus chat')
  step.call([[0x20, true, driver.state([0x20])]], [0x20])
  step.call([[0x10, true], [0x09, true]], [0x10, 0x09, 0x20])
  step.call([[0x10, false], [0x09, false]], [0x20])
  65.times { step.call([], [0x20]) }
  assert(bob.jump_left.zero? && guest.instance_variable_get(:@event_sequence) == 3, 'Space held in chat leaked a jump on focus return')
  step.call([[0x20, false]])
  guest.instance_variable_set(:@network_wait, true)
  step.call([[0x20, true, driver.state([0x20])]], [0x20])
  3.times { step.call([], [0x20]) }
  guest.instance_variable_set(:@network_wait, false)
  65.times { step.call([], [0x20]) }
  assert(bob.jump_left.zero? && guest.instance_variable_get(:@event_sequence) == 3, 'Space held across network wait jumped on resume')
  step.call([[0x20, false]])
  alice = engine.players[0]
  alice.x, alice.y, alice.angle = 3.0, 2.0, 0.0
  bob.x, bob.y, bob.health = 3.0, 5.0, 7
  assert(engine.command(0, 'fire') && bob.health.zero?, 'Native respawn test did not create a real death')
  5.times { step.call }
  h.commit_kill
  step.call([[0x20, true, driver.state([0x20])]], [0x20])
  430.times { step.call([], [0x20]) }
  assert(bob.health == 100 && bob.jump_left.zero? && guest.instance_variable_get(:@event_sequence) == 3, 'Held Space bypassed death/respawn release guards')
  step.call([[0x20, false]])
  step.call(tap.call(0x20))
  6.times { step.call }
  assert(bob.jump_left > 0 && guest.instance_variable_get(:@event_sequence) == 4, 'Fresh Space failed after native respawn')
  puts 'PASS native Form/KeyboardState Space -> guest Client -> real EventChannel/Engine: quick tap, single held press, modifiers, chat, pause and actual respawn release guards'
ensure
  h.close
end
