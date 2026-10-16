require_relative '../../support/background_help_native'
require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'
module GameSurfaces; module ActionEmitter; end; end
require_relative '../../../lib/game_surfaces/deathmatch_surface'
GameRoomTestLocalization.use_language('en') if defined?(BinaryRulesLoad)

clock = Struct.new(:now).new(0.0)
driver = DeathmatchClientTest::KeyboardDriver.new(clock)
$native_tutorial_driver = driver
EltenAPI::KeyboardState.reset
spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
  viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
surface = GameSurfaces::DeathmatchSurface.new(spec)
field = surface.fields.first
field.instance_variable_set(:@clock, -> { clock.now })
form = GameRoomUI::Form.new(surface.fields, quiet: true)
form.focus
engine = GameRoomDeathmatch::Engine.new(player_count: 2)
step = ->(events = [], held = []) do
  driver.frame(form, events, held: held)
  input = surface.input(form)
  engine.aim(0, input.fetch(:aim, 0))
  input
end
tap = ->(key, modifiers = []) do
  keys = modifiers + [key]
  modifiers.map { |code| [code, true, driver.state([code])] } +
    [[key, true, driver.state(keys)], [key, false]] + modifiers.reverse.map { |code| [code, false] }
end
step.call
step.call(tap.call(0x4A))
assert(engine.players[0].angle == 355, 'Native J tap did not turn the real player exactly five degrees left')
assert(surface.input(form)[:aim] == 0, 'A consumed keyboard turn was applied twice')
[ [0x4C, 5], [0x25, -5], [0x27, 5], [0x55, -45], [0x4F, 45], [0x51, -90], [0x45, 90] ].each do |key, degrees|
  step.call
  engine.players[0].angle = 0
  step.call(tap.call(key))
  assert(engine.players[0].angle == degrees % 360, "Key #{key} did not turn exactly #{degrees} degrees")
end
[[0x55, -90], [0x4F, 90]].each do |key, degrees|
  step.call
  engine.players[0].angle = 0
  step.call(tap.call(key, [0x10]))
  assert(engine.players[0].angle == degrees % 360, 'A fully released Shift+U/O did not match Q/E')
end
step.call
engine.players[0].angle = 0
step.call([[0x4C, true, driver.state([0x4C])]], [0x4C])
turn_start = clock.now
held_angle = -> { elapsed = [clock.now - turn_start - 0.08, 0].max; 5 + 90 * elapsed + 900 * elapsed**2 }
assert(engine.players[0].angle == 5, 'Held turn has no immediate initial step')
step.call([], [0x4C])
assert(engine.players[0].angle == 5 && held_angle.call == 5, 'Held turn repeated within its 80ms tap delay')
clock.now += 0.2
step.call([], [0x4C])
assert((engine.players[0].angle - held_angle.call).abs < 1e-8 && held_angle.call > 5, 'Held turn does not follow the ramp after the delay')
released_angle = engine.players[0].angle
step.call([[0x4C, false]])
clock.now += 1
step.call
assert(engine.players[0].angle == released_angle, 'Released turn drifted or replayed backlog')
[0x4B, 0xA2, 0xA3].each do |key|
  step.call
  input = step.call(tap.call(key))
  assert(input[:fire], "Key #{key} did not fire on a short tap")
  assert(!surface.input(form)[:fire], 'A released firing tap was consumed twice')
end
step.call
keys = [0xA3, 0x57, 0x4A]
input = step.call(keys.map { |key| [key, true, driver.state(keys)] }, keys)
assert(input[:fire] && input[:forward] == 1 && input[:aim] == -5,
  'Right Ctrl cannot fire while walking and turning')
step.call(keys.map { |key| [key, false] })
[0x52, 0x70, 0x09].each do |key|
  step.call
  input = step.call(tap.call(key, [0x11]))
  assert(!input[:fire] && input[:commands].empty?, 'A Ctrl shortcut fired or reloaded the weapon')
end
step.call
input = step.call(tap.call(0x20))
assert(!input[:fire] && input[:commands] == ['jump'], 'Space did not request a single jump instead of firing')
step.call
input = step.call(tap.call(0x20, [0x11]))
assert(input[:commands] == ['jump'], 'Holding Ctrl to fire prevents the Space jump')
spoken = []
surface.define_singleton_method(:speak) { |text| spoken << text }
surface.present(engine.snapshot, '')
surface.handle_command('health')
assert(spoken.last == '100 health.', 'Health announcement does not begin with the number')
puts 'PASS keyboard controls, jump request, shortcut isolation and number-first health'
