require_relative 'support/aim_v13'

clock = Struct.new(:now).new(0.0)
program = RadarProgramProbe.new
map = DeathmatchAimV13.map
engine = GameRoomDeathmatch::Engine.new(player_count: 3, map: map)
engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4, 4, 0
engine.players[1].x, engine.players[1].y = 4, 14
engine.players[2].x, engine.players[2].y = 3, 7
snapshot = engine.snapshot.merge('fx' => [])
audio = GameRoomDeathmatch::Audio.new(program, clock: -> { clock.now })
audio.map = map
audio.load
voice = ->(asset) { program.sounds.reverse.find { |id, _, sound| id == asset && !sound.closed }&.last }
update = -> { audio.update(snapshot, viewer: 0, paused: false) }
update.call
lock = voice.call('deathmatch_target_lock')
assert(lock&.playing?, 'Hittable target has no distinct lock cue')
other = voice.call('deathmatch_radar')
assert(other&.playing? && other.pan < 0, 'Lock suppresses the separate off-axis enemy radar')
assert(program.sounds.count { |id, _, sound| id == 'deathmatch_radar' && sound.playing? } == 1, 'Locked seat also plays its normal radar')
clock.now = 0.149
update.call
assert(lock.plays == 1, 'Lock repeated before 150ms')
clock.now = 0.15
update.call
assert(lock.plays == 2, 'Lock did not repeat at 150ms')
snapshot['p'][0][2] = 20
clock.now = 0.2
update.call
assert(!lock.playing? && voice.call('deathmatch_radar').playing?, 'Turning off the ray did not restore cone radar')
assert(GameRoomDeathmatch::AimAssist.radar_interval(0) == 0.12, 'Zero-error cone interval is not 120ms')
assert((GameRoomDeathmatch::AimAssist.radar_interval(-10) - 0.212).abs < 1e-9, 'Cone interval ignores angle magnitude')
assert([20, 30, 40].all? { |angle| GameRoomDeathmatch::AimAssist.radar_interval(angle) == 0.304 }, 'Outer cone changed cadence')
audio.teams = [0, 1, 0]
snapshot['p'][0][2] = 0
update.call
assert(lock.playing? && voice.call('deathmatch_radar_friend')&.playing?, 'Enemy lock suppressed independent friend cue')
audio.teams = [0, 0, 0]
update.call
assert(!lock.playing?, 'Allied player activated the lock')
audio.teams = nil
snapshot['p'][0][10] = 0.2
update.call
assert(lock.playing?, 'Own jump interrupted the lock')
snapshot['p'][0][10] = 0.0
audio.teams = nil
saved = Marshal.load(Marshal.dump(snapshot))
[
  -> { snapshot['p'][0][3] = 0 },
  -> { snapshot['p'][1][3] = 0 },
  -> { snapshot['p'][1][10] = 0.2 },
  -> { snapshot['p'][0][12] = 4 }
].each do |invalidate|
  snapshot = Marshal.load(Marshal.dump(saved))
  update.call
  invalidate.call
  update.call
  assert(!lock.playing?, 'Invalid shooter/target or melee range retained lock')
end
snapshot = Marshal.load(Marshal.dump(saved))
update.call
program.enabled = false
audio.tick
assert(!lock.playing?, 'Private mute did not stop lock')
program.enabled = true
audio.tick
assert(lock.playing?, 'Private unmute did not restore lock')
volume = lock.volume
program.gain = 0.5
audio.tick
assert((lock.volume - volume * 0.5).abs < 1e-9, 'Lock ignores gain')
[-> { audio.update(snapshot, viewer: nil, paused: false) }, -> { audio.update(nil, viewer: 0, paused: false) },
 -> { audio.update(snapshot, viewer: 0, paused: true) }, -> { audio.update(snapshot, viewer: 0, paused: false, radar_paused: true) },
 -> { audio.reset }, -> { audio.silence }].each do |stop|
  update.call
  stop.call
  audio.tick
  assert(!lock.playing?, 'Paused/observer/reset/silenced feedback returned on tick')
end
audio.close
assert(program.sounds.all? { |_, _, sound| sound.closed }, 'Close leaked lock/radar handles')
puts 'PASS v13 distinct lock, cadence, cone exclusivity, ally independence, range, jump/death, preferences and lifecycle'

context = GameRoomDeathmatch::AimAssist.new
context.map = map
snapshot = Marshal.load(Marshal.dump(saved))
snapshot['p'][2][3] = 0
context.update(snapshot, viewer: 0, teams: nil)
assert(context.target(0) == 1 && context.target(10).nil?, 'Shared lock query does not use the predicted angle')
snapshot['p'][2][0, 4] = [4, 8, 0, 100]
assert(context.target(0) == 2, 'Shared lock does not select the nearest first hit')
snapshot['p'][2][3] = 0
[0, 1, 4, 9].each do |weapon|
  snapshot['p'][0][12] = weapon
  range = GameRoomDeathmatch::Weapons.fetch(weapon).range
  snapshot['p'][1][1] = 4 + range + 0.69
  assert(context.target(0) == 1, 'Lock does not include the weapon hitbox boundary')
  snapshot['p'][1][1] += 0.02
  assert(context.target(0).nil?, 'Lock exceeds the selected weapon range')
end
snapshot['p'][0][12] = 0
snapshot['p'][1][1] = 14
context.map = DeathmatchAimV13.map(door: true)
%w[0 1].each do |door_state|
  snapshot['d'] = door_state
  context.update(snapshot, viewer: 0, teams: nil)
  assert(context.target(0).nil?, 'Lock ignores the actual firing rule for open/closed RTR doors')
end
context.map = GameRoomDeathmatch::Maps.fetch('arena')
snapshot['p'][0][0, 3] = [8, 8, 90]
snapshot['p'][1][0, 2] = [12, 8]
context.update(snapshot, viewer: 0, teams: nil)
assert(context.target(90).nil?, 'Lock penetrates a wall')

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program, clock: -> { clock.now })
audio.map = map
audio.load
snapshot = Marshal.load(Marshal.dump(saved))
snapshot['p'][2][3] = 0
snapshot['p'][0][2] = 10
clock.now = 0
audio.update(snapshot, viewer: 0, paused: false)
radar = program.sounds.find { |id, _, _| id == 'deathmatch_radar' }.last
clock.now = 0.211
audio.tick
assert(radar.plays == 1, '10-degree radar pulse is premature')
clock.now = 0.212
audio.tick
assert(radar.plays == 2, '10-degree radar did not pulse after 212ms')
snapshot['p'][0][2] = 25
clock.now = 0.5
audio.update(snapshot, viewer: 0, paused: false)
assert(radar.plays == 2, 'Outer-cone cadence ignored the previous pulse')
clock.now = 0.516
audio.tick
assert(radar.plays == 3, 'Outer-cone radar did not retain 304ms cadence')
snapshot['p'][0][0, 3] = [8, 8, 90]
snapshot['p'][1][0, 2] = [12, 8]
audio.map = GameRoomDeathmatch::Maps.fetch('arena')
audio.update(snapshot, viewer: 0, paused: false)
assert(program.sounds.none? { |id, _, sound| id == 'deathmatch_target_lock' && sound.playing? }, 'Audio lock penetrates a wall')
snapshot['p'][0][0, 3] = [4, 4, 0]
snapshot['p'][1][0, 2] = [4, 14]
audio.map = DeathmatchAimV13.map(door: true)
%w[0 1].each do |door_state|
  snapshot['d'] = door_state
  audio.update(snapshot, viewer: 0, paused: false)
  assert(program.sounds.none? { |id, _, sound| id == 'deathmatch_target_lock' && sound.playing? }, 'Audio lock ignores RTR door firing rules')
end
audio.map = map
snapshot['p'][0][12] = 15
snapshot['p'][1][1] = 34
audio.update(snapshot, viewer: 0, paused: false)
assert(program.sounds.any? { |id, _, sound| id == 'deathmatch_target_lock' && sound.playing? && sound.volume > 0 }, 'Ranged lock was silenced at the 25-unit radar boundary')
audio.close
puts 'PASS v13 exact pulse schedule, shared predicted-angle query, first hit, firearm/melee ranges and walls/doors'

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
  guest = h.clients['Bob']
  program = RadarProgramProbe.new
  audio = GameRoomDeathmatch::Audio.new(program, clock: -> { h.now })
  audio.load
  guest.instance_variable_set(:@audio, audio)
  guest.attach_view(form, surface)
  host = h.clients['Alice']
  host.engine.players[0].x, host.engine.players[0].y = 2, 12
  host.engine.players[1].x, host.engine.players[1].y, host.engine.players[1].angle = 2, 2, 45
  10.times do
    driver.frame(form)
    h.native_bus.finish
    host.frame
  end
  before = Marshal.load(Marshal.dump(guest.snapshot))
  driver.frame(form, [[0x55, true, driver.state([0x55])], [0x55, false]])
  lock = program.sounds.find { |id, _, _| id == 'deathmatch_target_lock' }&.last
  assert(lock&.playing?, 'Guest lock waits for the host echo rather than locally predicted heading')
  assert(host.engine.players[1].angle == 45 && guest.snapshot['p'] == before['p'], 'Local prediction mutated authoritative or received players')
  assert(surface.aim_snapshot['p'][1][2] == 0, 'Audio view did not copy the predicted guest heading')
  guest.detach_view
  audio.tick
  assert(!lock.playing?, 'Guest detach retained lock feedback')
ensure
  h.close
end
puts 'PASS v13 native guest input -> Client -> Audio predicts locally without changing host/network state; detach clears lock'
