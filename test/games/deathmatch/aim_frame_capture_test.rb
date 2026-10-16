require_relative 'support/aim_v13'
require_relative '../../../lib/deathmatch/training_bot'

# Exercise the real local player/physics/audio path. The relay and sound handles
# are probes; this does not claim to test a live account or audible playback.
def moving_aim_trial(direction:, dt:, fire:)
  map = DeathmatchAimV13.map
  h = DeathmatchClientTest::Harness.new(players: ['Alice', 'bot:1:1:en01'], viewers: ['Alice'], native: true,
    engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args.merge(map: map)) },
    bot_factory: ->(seat) { GameRoomDeathmatch::TrainingBot.new(seat, human_seats: [0], seed: 0) })
  driver = DeathmatchClientTest::KeyboardDriver.new(h)
  $native_tutorial_driver = driver
  EltenAPI::KeyboardState.reset
  client = h.clients.fetch('Alice')
  client.instance_variable_set(:@map, map)
  client.instance_variable_set(:@doors, GameRoomDeathmatch::Doors.new(map))
  h.advance(5, seconds: 0.02)
  spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: h.replay.players,
    viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  surface.fields.first.instance_variable_set(:@clock, -> { h.now })
  surface.instance_variable_get(:@mouse).define_singleton_method(:sample) { |**_| {aim: 0.0, fire: false, commands: []} }
  form = GameRoomUI::Form.new(surface.fields, quiet: true)
  form.focus
  program = RadarProgramProbe.new
  audio = GameRoomDeathmatch::Audio.new(program, clock: -> { h.now })
  audio.map = map
  audio.load
  client.instance_variable_set(:@audio, audio)
  client.attach_view(form, surface)
  3.times { driver.frame(form); h.native_bus.finish }
  engine = client.engine
  shooter, target = engine.players
  shooter.x, shooter.y, shooter.angle = 20.0, 20.0, (-5.0 * direction) % 360
  target.x, target.y, target.angle = 20.0 + 0.695 * direction, 27.0, (180 + 5.67 * direction) % 360
  target.shield_left = 0
  bot = GameRoomDeathmatch::TrainingBot.new(1, human_seats: [0], seed: 0)
  bot.input(engine, dt)
  client.instance_variable_get(:@bots)[1] = bot
  surface.clear_input
  client.instance_variable_set(:@snapshot, engine.snapshot)
  client.send(:present)
  assert(program.sounds.none? { |asset, _, sound| asset == 'deathmatch_target_lock' && sound.plays > 0 }, 'Fixture already had a lock')
  keys = [direction == 1 ? 0x27 : 0x25]
  keys << 0x11 if fire
  h.now += dt - 0.02
  driver.frame(form, keys.map { |key| [key, true, driver.state(keys)] }, held: keys)
  h.native_bus.finish
  assert(!client.paused && target.health == (fire ? 93 : 100), 'Fixture paused or changed the actual shot')
  assert(GameRoomDeathmatch::AimAssist.target(engine.snapshot['p'], 0, map: map).nil?, 'Bot did not leave the ray within the frame')
  lock = program.sounds.find { |asset, _, _| asset == 'deathmatch_target_lock' }&.last
  assert(lock&.playing? && lock.plays == 1, "Lost short aim acquisition: direction=#{direction}, dt=#{dt}, fire=#{fire}")

  # A new frame without any valid aim must cut the clip even after only 20ms.
  # No minimum playback duration, deferred cue or completed-clip guarantee.
  target.x, target.y = 30, 35
  driver.frame(form, keys.map { |key| [key, false] })
  h.native_bus.finish
  assert(!lock.playing?, 'Aim sound continued after losing the target')
  client.send(:present)
  audio.tick
  assert(lock.plays == 1 && !lock.playing?, 'Present/tick replayed a consumed acquisition')
ensure
  h&.close
end

[1, -1].product([0.02, 0.04], [false, true]).each do |direction, dt, fire|
  moving_aim_trial(direction: direction, dt: dt, fire: fire)
end
puts 'PASS short host acquisitions survive bot movement, with/without firing, both directions and 20/40ms frames; immediate cutoff unchanged'

map = DeathmatchAimV13.map
new_engine = lambda do
  engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
  engine.players[0].x, engine.players[0].y, engine.players[0].angle = 20, 20, 0
  engine.players[1].x, engine.players[1].y, engine.players[1].shield_left = 20.695, 27, 0
  engine
end
engine = new_engine.call
engine.step(0.02, inputs: {1 => {strafe: 1}}, aim_seat: 0)
assert(engine.frame_aim_target == 1, 'Substep acquisition was not captured')
assert(GameRoomDeathmatch::AimAssist.target(engine.snapshot['p'], 0, map: map).nil?, 'Substep fixture still aims at final position')
snapshot = engine.snapshot
program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = map
audio.load
audio.update(snapshot, viewer: 0, paused: false, frame_aim_target: engine.frame_aim_target)
lock = program.sounds.find { |asset, _, _| asset == 'deathmatch_target_lock' }.last
assert(lock.playing?, 'Audio ignored the real substep sample')

[
  {paused: true}, {radar_paused: true}, {viewer: nil},
  {change: ->(s) { s['p'][0][3] = 0 }},
  {change: ->(s) { s['p'][1][3] = 0 }},
  {change: ->(s) { s['p'][1][10] = 0.2 }},
  {teams: [0, 0]}, {assist: false}
].each do |scenario|
  audio.teams = nil
  audio.instance_variable_set(:@aim_assist_setting, true)
  audio.update(snapshot, viewer: 0, paused: false, frame_aim_target: 1)
  changed = Marshal.load(Marshal.dump(snapshot))
  scenario[:change]&.call(changed)
  audio.teams = scenario[:teams]
  audio.instance_variable_set(:@aim_assist_setting, scenario[:assist]) if scenario.key?(:assist)
  audio.update(changed, viewer: 0, paused: false, frame_aim_target: 1, **scenario.slice(:paused, :radar_paused, :viewer))
  assert(!lock.playing?, "Invalid frame sample survived #{scenario.keys}")
end
audio.close

[{}, {aim_seat: 0}, {aim_seat: 1}, {aim_seat: nil}].each do |options|
  fresh = new_engine.call
  fresh.step(0.02, inputs: {1 => {strafe: 1}}, aim_seat: 0)
  fresh.players[1].x = 30
  fresh.step(0.02, **options)
  assert(fresh.frame_aim_target.nil?, 'Frame sample survived another step or observer change')
end
engine.step(0, aim_seat: 0)
assert(engine.frame_aim_target.nil?, 'Zero-time step retained old acquisition')

[
  ->(e) { e.players[0].health = 0 }, ->(e) { e.players[1].health = 0 },
  ->(e) { e.players[1].jump_left = 0.3 }, ->(e) { e.assign_teams([0, 0]) },
  ->(e) { e.players[1].y = 45 },
  ->(e) { e.inventories[0].select(4) }
].each_with_index do |invalidate, index|
  fresh = new_engine.call
  invalidate.call(fresh)
  fresh.step(0.02, aim_seat: 0)
  assert(fresh.frame_aim_target.nil?, "Engine captured a non-hittable target: #{index}")
end

observed, control = new_engine.call, new_engine.call
100.times do |i|
  inputs = {0 => {turn: i.even? ? 1 : -1, fire: i % 3 == 0}, 1 => {strafe: i < 50 ? 1 : -1}}
  observed.step(0.02, inputs: inputs, aim_seat: 0)
  control.step(0.02, inputs: inputs)
  assert(observed.snapshot == control.snapshot && observed.drain_kills == control.drain_kills, 'Aim observation changed physics or transmitted state')
end
puts 'PASS frame-only lifetime, pause/observer/death/jump/team/setting guards, unchanged combat and snapshots'
