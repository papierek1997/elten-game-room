require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/engine'

def assert(value, message)
  raise message unless value
end

require_relative '../../support/deathmatch_audio'

program = RadarProgramProbe.new
current_radar = -> { program.sounds.reverse.find { |asset, _, sound| asset == 'deathmatch_radar' && !sound.closed }&.last }
clock = Struct.new(:now).new(0.0)
audio = GameRoomDeathmatch::Audio.new(program, clock: -> { clock.now })
audio.load
engine = GameRoomDeathmatch::Engine.new(player_count: 3)
engine.players[0].x, engine.players[0].y = 4.0, 4.0
engine.players[0].angle = 20.0
engine.players[1].x, engine.players[1].y = 4.0, 8.0
engine.players[2].x, engine.players[2].y = 4.0, 12.0
snapshot = engine.snapshot.merge('fx' => [])
audio.update(snapshot, viewer: 0, paused: false)
radars = program.sounds.select { |asset, _, _| asset == 'deathmatch_radar' }
assert(radars.length == 2, 'target acquisition does not own one local radar handle per opponent')
_, looped, radar = radars.first
assert(!looped && radar.playing? && radar.volume > 0, 'aiming at a live target does not start a radar pulse')
assert(program.managed.include?(radar), 'radar handle is not managed by the program')
assert(program.sounds.none? { |_, loop, _| loop }, 'radar allocated continuous loops')
assert(radar.pan < 0.0, 'local cone feedback is not positioned toward the off-axis target')
20.times { audio.update(snapshot, viewer: 0, paused: false); audio.tick }
audio.load
assert(radar.plays == 1 && radar.seeks == 1, 'steady aim restarts or rewinds the radar every frame')
assert(program.sounds.count { |asset, _, _| asset == 'deathmatch_radar' } == 2, 'reloading duplicates the radar')
puts 'PASS Deathmatch radar: per-opponent managed pulse voices, audible acquisition and no frame-by-frame restart'
snapshot['p'][0][2] = 200.0
clock.now += 0.304
audio.update(snapshot, viewer: 0, paused: false)
audio.tick
assert(!radar.playing?, 'turning away leaves the target-acquisition cue playing')
snapshot['p'][0][2] = 20.0
clock.now += 0.304
audio.update(snapshot, viewer: 0, paused: false)
radar = current_radar.call
assert(radar.playing? && radar.plays == 1 && radar.seeks == 1, 'reacquiring a target does not start its new cue once')
puts 'PASS Deathmatch radar: aim loss stops the cue and reacquisition resumes it'
[
  ['pause', -> { audio.update(snapshot, viewer: 0, paused: true) }],
  ['missing snapshot', -> { audio.update(nil, viewer: 0, paused: false) }],
  ['silence', -> { audio.silence }],
  ['reset', -> { audio.reset }]
].each do |name, stop|
  audio.update(snapshot, viewer: 0, paused: false)
  radar = current_radar.call
  assert(radar.playing?, "#{name} was not tested with an active cue")
  stop.call
  assert(!radar.playing?, "#{name} leaves the radar ringing")
  plays = radar.plays
  3.times { audio.tick }
  assert(!radar.playing? && radar.plays == plays, "#{name} reacquires a stale target on tick")
end
audio.update(snapshot, viewer: 0, paused: false)
radar = current_radar.call
audio.close
audio.tick
audio.close
assert(radar.closed && !radar.playing?, 'close leaves radar alive')
assert(program.released.count(radar) == 1, 'close leaks or double-releases radar')
audio.load
audio.tick
replacement = program.sounds.last.last
assert(!replacement.playing?, 'reload after close revives stale targeting')
audio.close
puts 'PASS Deathmatch radar: pause, absent state, detach silence, reset and idempotent close clear stale targeting'
audio.load
audio.update(snapshot, viewer: 0, paused: false)
radar = current_radar.call
full_volume = radar.volume
program.gain = 0.5
audio.tick
assert((radar.volume - full_volume * 0.5).abs < 0.000001, 'radar ignores the current game volume')
[[:enabled, false, true], [:gain, 0.0, 1.0]].each do |setting, muted, restored|
  program.public_send("#{setting}=", muted)
  audio.tick
  assert(!radar.playing?, "#{setting} mute leaves the radar loop running")
  plays = radar.plays
  3.times { audio.tick }
  assert(radar.plays == plays, 'muted radar restarts on every tick')
  program.public_send("#{setting}=", restored)
  audio.tick
  assert(radar.playing?, 'unmuting does not restore current target feedback')
end
audio.close
puts 'PASS Deathmatch radar: current private sound settings control volume, mute and resume'
audio.load
radar = program.sounds.last.last
base = engine.snapshot.merge('fx' => [])
[
  ['observer', nil, ->(state) {}],
  ['dead viewer', 0, ->(state) { state['p'][0][3] = 0 }],
  ['dead opponents', 0, ->(state) { state['p'].drop(1).each { |row| row[3] = 0 } }],
  ['outside radar', 0, ->(state) { state['p'].drop(1).each { |row| row[0, 2] = [50.0, 4.0] } }],
  ['pillar', 0, ->(state) { state['p'][0][0, 3] = [8.0, 8.0, 90.0]; state['p'].drop(1).each { |row| row[0, 2] = [12.0, 8.0] } }]
].each do |name, viewer, arrange|
  audio.update(base, viewer: 0, paused: false)
  radar = current_radar.call
  assert(radar.playing?, "#{name}: cue was not acquired before loss")
  state = Marshal.load(Marshal.dump(base))
  arrange.call(state)
  audio.update(state, viewer: viewer, paused: false)
  audio.tick
  assert(!radar.playing?, "#{name}: radar cues a target that cannot be acquired")
end
state = Marshal.load(Marshal.dump(base))
state['p'][1][2] = 200.0
audio.update(state, viewer: 1, paused: false)
radar = current_radar.call
assert(radar.playing?, 'second seat cannot acquire target zero')
state['p'][1][4], state['p'][1][5] = 0, 3.1
audio.update(state, viewer: 1, paused: false)
assert(radar.playing?, 'aim feedback incorrectly requires a loaded ready weapon')
state['p'][0][3] = 0
state['p'][1][2] = 20.0
clock.now += 0.304
audio.update(state, viewer: 1, paused: false)
assert(!radar.playing?, 'Dead target retains its former radar voice')
radar = current_radar.call
assert(radar.playing? && radar.plays == 1, 'New front target did not receive its own pulse')
audio.close
missing = RadarProgramProbe.new
missing.define_singleton_method(:create_sound_from_asset) { |asset, loop:| asset == 'deathmatch_radar' ? nil : super(asset, loop: loop) }
optional = GameRoomDeathmatch::Audio.new(missing)
optional.load
optional.update(base, viewer: 0, paused: false)
optional.silence
optional.reset
optional.close
puts 'PASS Deathmatch radar: observer/death/occlusion safety, both seats, reload aiming, target transitions and absent asset tolerance'
assert(audio.method(:update).parameters.any? { |_, name| name == :radar_paused }, 'audio cannot pause aiming feedback while presenting a pending lethal shot')
audio.load
audio.update(base, viewer: 0, paused: false)
radar = current_radar.call
assert(radar.playing?, 'pending-kill test did not start with acquired target')
shot_state = base.merge('fx' => [[100, 'shot', 0, 4.0, 4.0, 1], [101, 'death', 1, 4.0, 8.0, 0]])
audio.update(shot_state, viewer: 0, paused: false, radar_paused: true)
audio.tick
assert(!radar.playing?, 'pending score commit leaves radar audible during paused gameplay')
['deathmatch_shot', GameRoomDeathmatch::CharacterVoices.asset('soldier', nil, 'death', 101)].each do |asset|
  assert(program.sounds.any? { |name, _, sound| name == asset && sound.playing? }, "pausing radar suppressed #{asset}")
end
audio.close
puts 'PASS Deathmatch radar: pending-kill radar pause preserves lethal shot and death effects'
