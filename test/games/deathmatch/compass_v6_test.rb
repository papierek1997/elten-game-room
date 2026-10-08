require_relative '../../support/background_help_native'
require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'
module GameSurfaces; module ActionEmitter; end; end
require_relative '../../../lib/game_surfaces/deathmatch_surface'
GameRoomTestLocalization.use_language('en') if defined?(BinaryRulesLoad)

def deathmatch_compass_tap(driver, key, modifiers = [])
  modifiers.map { |code| [code, true, driver.state([code])] } +
    [[key, true, driver.state(modifiers + [key])], [key, false]] + modifiers.reverse.map { |code| [code, false] }
end

def deathmatch_compass_spoken
  SpeechOutput.calls.map(&:first)
end

clock = Struct.new(:now).new(0.0)
driver = DeathmatchClientTest::KeyboardDriver.new(clock)
$native_tutorial_driver = driver
EltenAPI::KeyboardState.reset
spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
  viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
surface = GameSurfaces::DeathmatchSurface.new(spec)
surface.fields.first.instance_variable_set(:@clock, -> { clock.now })
form = GameRoomUI::Form.new(surface.fields, quiet: true)
form.focus
engine = GameRoomDeathmatch::Engine.new(player_count: 2)
step = ->(events = [], held = []) do
  driver.frame(form, events, held: held)
  surface.present(engine.snapshot, '')
  input = surface.input(form)
  engine.aim(0, input.fetch(:aim, 0))
  input
end
surface.present(engine.snapshot, '')
step.call

engine.players[0].x, engine.players[0].y, engine.players[0].angle = 16, 12, 0
step.call
SpeechOutput.reset
expected = ['North-east.', 'East.', 'South-east.', 'South.', 'South-west.', 'West.', 'North-west.', 'North.']
expected.each do |label|
  step.call(deathmatch_compass_tap(driver, 0x4F))
  step.call
end
assert(deathmatch_compass_spoken == expected, "O did not name all eight directions clockwise: #{deathmatch_compass_spoken.inspect}")
assert(SpeechOutput.calls.all? { |_text, _method, interrupt| interrupt == true }, 'A heading announcement does not interrupt the previous speech')

engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4, 4, 0
engine.command(0, 'turn_right')
engine.step(0.5, inputs: {0 => {forward: 1, strafe: 0, turn: 0}})
assert(engine.players[0].x > 5 && (engine.players[0].y - 4).abs < 0.001, 'East (90 degrees) does not move towards larger x')
engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4, 4, 0
engine.step(0.5, inputs: {0 => {forward: 1, strafe: 0, turn: 0}})
assert(engine.players[0].y > 5 && (engine.players[0].x - 4).abs < 0.001, 'North (0 degrees) does not move towards larger y')
engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4, 4, 0
step.call
surface.handle_command('coordinates')
assert(deathmatch_compass_spoken.last == '4, 4, your position.', 'B does not read the same x/y map axes')
SpeechOutput.reset
surface.handle_command('facing')
assert(deathmatch_compass_spoken.last == 'Facing 0 degrees. North is 0, east is 90.', 'Z no longer matches the compass base')

[[0x55, [], 0, 'North-west.'], [0x4F, [], 0, 'North-east.'], [0x55, [0x10], 0, 'West.'], [0x4F, [0x10], 0, 'East.'],
 [0x51, [], 0, 'West.'], [0x45, [], 0, 'East.'], [0x4F, [], 10, 'North-east.'], [0x4F, [], 23, 'East.'],
 [0x45, [], 22.4, 'East.'], [0x45, [], 22.6, 'East.'], [0x51, [], 350, 'West.'], [0x55, [], 30, 'North.'],
 [0x45, [], 300, 'North.'], [0x45, [], 280, 'North.'], [0x55, [], 22.4, 'North-west.']].each do |key, modifiers, start, label|
  engine.players[0].angle = start
  clock.now += GameSurfaces::DeathmatchSurface::HEADING_HOLD + 0.5
  step.call
  step.call
  SpeechOutput.reset
  step.call(deathmatch_compass_tap(driver, key, modifiers))
  assert(deathmatch_compass_spoken == [label], "Key #{key} #{modifiers.inspect} from #{start} said #{deathmatch_compass_spoken.inspect} instead of #{label}")
end

[0x4A, 0x4C, 0x25, 0x27].each do |key|
  engine.players[0].angle = 0
  clock.now += GameSurfaces::DeathmatchSurface::HEADING_HOLD + 0.5
  step.call
  SpeechOutput.reset
  step.call(deathmatch_compass_tap(driver, key))
  step.call([[key, true, driver.state([key])]], [key])
  8.times { step.call([], [key]) }
  step.call([[key, false]])
  assert(deathmatch_compass_spoken.empty?, "Small turn key #{key} announced a direction: #{deathmatch_compass_spoken.inspect}")
  assert(engine.players[0].angle != 0, "Small turn key #{key} did not turn")
end

mouse = surface.instance_variable_get(:@mouse)
mouse_aim = 45.0
mouse.define_singleton_method(:sample) { |active:, enabled: true| {aim: active && enabled ? mouse_aim : 0, fire: false, commands: []} }
engine.players[0].angle = 0
clock.now += GameSurfaces::DeathmatchSurface::HEADING_HOLD + 0.5
SpeechOutput.reset
3.times { step.call }
assert(deathmatch_compass_spoken.empty? && engine.players[0].angle == 135, "Mouse turning announced a direction: #{deathmatch_compass_spoken.inspect}")
mouse_aim = 0.0

engine.players[0].angle = 0
clock.now += GameSurfaces::DeathmatchSurface::HEADING_HOLD + 0.5
step.call
SpeechOutput.reset
step.call([[0x4F, true, driver.state([0x4F])]], [0x4F])
repeat = GameSurfaces::DeathmatchField::SNAP_REPEAT_SPEED
40.times { step.call([], [0x4F]) }
step.call([[0x4F, false]])
turned = engine.players[0].angle
assert(deathmatch_compass_spoken.length >= 2, "Held O repeats did not announce each step: #{deathmatch_compass_spoken.inspect}")
assert(deathmatch_compass_spoken.last == expected[((turned / 45.0).round - 1) % 8], "Held O ended at #{turned} but said #{deathmatch_compass_spoken.last}")
assert(repeat > 0, 'Snap repeat speed is missing')

engine.players[0].angle = 0
clock.now += GameSurfaces::DeathmatchSurface::HEADING_HOLD + 0.5
step.call
SpeechOutput.reset
stale = engine.snapshot
fast = ->(events) do
  driver.frame(form, events)
  surface.present(stale, '')
  surface.input(form)
end
fast.call(deathmatch_compass_tap(driver, 0x4F))
fast.call([])
fast.call(deathmatch_compass_tap(driver, 0x4F))
fast.call([])
fast.call(deathmatch_compass_tap(driver, 0x45))
assert(deathmatch_compass_spoken == ['North-east.', 'East.', 'South.'], "Fast turns before a fresh snapshot used a stale heading: #{deathmatch_compass_spoken.inspect}")
assert(SpeechOutput.queue == ['South.'], "Fast turns queued speech instead of interrupting: #{SpeechOutput.queue.inspect}")
clock.now += 1.5
SpeechOutput.reset
fast.call(deathmatch_compass_tap(driver, 0x4F))
assert(deathmatch_compass_spoken == ['North-east.'], "An old local heading outlived the snapshot: #{deathmatch_compass_spoken.inspect}")

engine.players[0].angle = 0
step.call
surface.clear_input
SpeechOutput.reset
fast.call(deathmatch_compass_tap(driver, 0x4F))
assert(deathmatch_compass_spoken == ['North-east.'], 'clear_input kept an old local heading')

engine.players[0].angle = 0
clock.now += GameSurfaces::DeathmatchSurface::HEADING_HOLD + 0.5
step.call
SpeechOutput.reset
fast.call(deathmatch_compass_tap(driver, 0x4F))
fast.call([])
respawned = Marshal.load(Marshal.dump(stale))
respawned['p'][0][2], respawned['p'][0][9] = 180.0, respawned['p'][0][9] + 1
driver.frame(form, deathmatch_compass_tap(driver, 0x4F))
surface.present(respawned, '')
surface.input(form)
assert(deathmatch_compass_spoken == ['North-east.', 'South-west.'], "A respawn kept the previous life's predicted heading: #{deathmatch_compass_spoken.inspect}")

mouse_aim = 0.0
engine.players[0].angle = 90
clock.now += GameSurfaces::DeathmatchSurface::HEADING_HOLD + 0.5
step.call
step.call
SpeechOutput.reset
mouse_aim = -45.0
input = step.call(deathmatch_compass_tap(driver, 0x4F))
mouse_aim = 0.0
assert(input[:aim] == 0 && deathmatch_compass_spoken == ['East.'], "A snap cancelled by the mouse was not announced: #{input[:aim]} #{deathmatch_compass_spoken.inspect}")

dead = Marshal.load(Marshal.dump(engine.snapshot))
dead['p'][0][3] = 0
SpeechOutput.reset
driver.frame(form, deathmatch_compass_tap(driver, 0x4F))
surface.present(dead, '')
assert(surface.input(form)[:aim] == 0 && deathmatch_compass_spoken.empty?, 'A dead player heard a heading')

observer_spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
  viewer: nil, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
observer = GameSurfaces::DeathmatchSurface.new(observer_spec)
observer.fields.first.instance_variable_set(:@clock, -> { clock.now })
observer_form = GameRoomUI::Form.new(observer.fields, quiet: true)
observer_form.focus
observer.present(engine.snapshot, '')
SpeechOutput.reset
driver.frame(observer_form, deathmatch_compass_tap(driver, 0x4F))
observer.input(observer_form)
assert(deathmatch_compass_spoken.empty?, 'An observer heard a heading')
puts 'PASS compass: eight directions after U/O/Shift+U/Shift+O/Q/E and held U/O, north = +y like Z, 45-degree rounding, interrupting speech, guest stale-snapshot heading, silent J/L/arrows/mouse, dead player and observer'

h = DeathmatchClientTest::Harness.new(native: true, viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(100)
  guest_driver = DeathmatchClientTest::KeyboardDriver.new(h)
  $native_tutorial_driver = guest_driver
  EltenAPI::KeyboardState.reset
  guest_spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
    viewer: 1, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
  guest = GameSurfaces::DeathmatchSurface.new(guest_spec)
  guest.fields.first.instance_variable_set(:@clock, -> { h.now })
  guest_form = GameRoomUI::Form.new(guest.fields, quiet: true)
  guest_form.focus
  bob = h.clients['Bob']
  bob.attach_view(guest_form, guest)
  guest_step = ->(events = [], deliver: true) do
    guest_driver.frame(guest_form, events)
    h.native_bus.finish if deliver
    h.clients['Alice'].frame if deliver
  end
  5.times { guest_step.call }
  host_engine = h.clients['Alice'].engine
  host_engine.players[1].angle = 0
  12.times { guest_step.call }
  SpeechOutput.reset
  guest_step.call(deathmatch_compass_tap(guest_driver, 0x4F), deliver: false)
  guest_step.call([], deliver: false)
  guest_step.call(deathmatch_compass_tap(guest_driver, 0x4F), deliver: false)
  assert(deathmatch_compass_spoken == ['North-east.', 'East.'], "Guest fast turns used the stale host heading: #{deathmatch_compass_spoken.inspect}")
  8.times { guest_step.call }
  assert(host_engine.players[1].angle == 90, "Guest snap turns did not reach the host: #{host_engine.players[1].angle}")
  SpeechOutput.reset
  guest_step.call(deathmatch_compass_tap(guest_driver, 0x45))
  assert(deathmatch_compass_spoken == ['South.'], "Guest heading after host confirmation is wrong: #{deathmatch_compass_spoken.inspect}")
  8.times { guest_step.call }
  assert(host_engine.players[1].angle == 180, 'Guest E did not reach the host')
  puts 'PASS compass through native guest EventChannel and real host Engine'
ensure
  h.close
end
