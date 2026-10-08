require_relative '../../../lib/deathmatch/audio'
require_relative '../../support/deathmatch_audio'

def assert(value, message)
  raise message unless value
end

program = RadarProgramProbe.new
engine = GameRoomDeathmatch::Engine.new(player_count: 2)
engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4.0, 4.0, 0.0
state = engine.snapshot.merge('fx' => [[1, 'step', 1, 4.0, 32.0, nil]])
state['p'][1][0, 2] = [4.0, 32.0]
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
audio.update(state, viewer: 0, paused: false)
step = program.sounds.find { |asset, _, _| asset == 'deathmatch_step_20_2' }.last
assert((step.volume - (1.0 - 28.0 / 30)).abs < 0.000001, "Far footsteps still sound close: distance 28 volume #{step.volume}")
previous = step.volume
[20, 10, 3].each do |distance|
  state['p'][1][1] = 4.0 + distance
  audio.update(state, viewer: 0, paused: false)
  expected = 1.0 - distance / 30.0
  assert((step.volume - expected).abs < 0.000001 && step.volume > previous,
    "Approaching footsteps do not grow with the Soldier distance curve at #{distance}")
  previous = step.volume
end
state['p'][1][0, 2] = [1.0, 4.0]
audio.update(state, viewer: 0, paused: false)
assert(step.pan < 0, 'Footstep attenuation lost source direction')
state['p'][1][0, 2] = [4.0, 34.0]
audio.update(state, viewer: 0, paused: false)
assert(step.volume.zero?, 'Distant footsteps retain a minimum volume')
state['fx'] = [[2, 'land', 1, 4.0, 32.0, nil]]
audio.update(state, viewer: 0, paused: false)
assert((step.volume - (1.0 - 28.0 / 30)).abs < 0.000001, 'Landing did not use footstep distance attenuation')
state['fx'] = [[3, 'step', 0, 4.0, 4.0, nil]]
audio.update(state, viewer: 0, paused: false)
own_step = program.sounds.reverse.find { |asset, _, sound| asset == 'deathmatch_step_20_2' && sound != step }.last
assert((own_step.volume - 0.312).abs < 0.000001 && own_step.pan.zero?, 'Own footstep level changed')
audio.close
puts 'PASS Soldier step-start attenuation, approaching source, far silence, stereo, landing and own-step level'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
state['fx'] = []
place = ->(degrees, distance) do
  angle = degrees * Math::PI / 180.0
  state['p'][1][0, 2] = [4.0 + Math.sin(angle) * distance, 4.0 + Math.cos(angle) * distance]
end
place.call(-20, 10)
audio.update(state, viewer: 0, paused: false)
radar = program.sounds.find { |asset, _, _| asset == 'deathmatch_radar' }.last
assert(radar.playing? && radar.pan < 0, 'Radar misses an opponent ahead and slightly to the left')
assert((radar.volume - 0.8125).abs < 0.000001, 'Radar ignores 40 m ping distance attenuation')
assert(GameRoomDeathmatch::Engine.target_in_aim(state['p'], 0).nil?, 'Broad radar acquisition widened the actual shot')
place.call(20, 15)
audio.update(state, viewer: 0, paused: false)
assert(radar.pan > 0 && (radar.volume - 0.71875).abs < 0.000001, 'Farther radar did not move right and become quieter')
state['p'][0][2] = 20
audio.update(state, viewer: 0, paused: false)
lock = program.sounds.find { |asset, _, _| asset == 'deathmatch_target_lock' }.last
assert(lock.playing? && lock.pan.abs < 0.000001 && !radar.playing?, 'Turning onto the firing ray did not center the lock cue')
state['p'][0][2] = 0
[-90, -40, 40, 70, 90].each do |degrees|
  place.call(degrees, 3)
  audio.update(state, viewer: 0, paused: false)
  radar = program.sounds.reverse.find { |asset, _, sound| asset == 'deathmatch_radar' && !sound.closed }.last
  assert(radar.playing?, "Radar misses the front half at #{degrees} degrees")
end
[-90.1, 90.1, 180].each do |degrees|
  place.call(degrees, 15)
  audio.update(state, viewer: 0, paused: false)
  assert(!radar.playing?, "Radar acquires beyond rear range at #{degrees}")
end
state['p'][0][2] = 90
state['p'][1][0, 2] = [28.0, 4.0]
audio.update(state, viewer: 0, paused: false)
radar = program.sounds.reverse.find { |asset, _, sound| asset == 'deathmatch_radar' && !sound.closed }.last
assert(radar.playing? && (radar.volume - 0.55).abs < 0.000001, 'Distant in-range radar has the wrong gain')
state['p'][1][0] = 29.0
audio.update(state, viewer: 0, paused: false)
assert(radar.playing? && (radar.volume - 0.53125).abs < 0.000001, 'Radar stopped at the former 25 m range boundary')
state['p'][0][2] = 0
audio.close
puts 'PASS radar front half, independent firing ray, distance attenuation, stereo, centering and rear range'

clock = Struct.new(:now).new(0.0)
program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program, clock: -> { clock.now })
audio.load
place.call(20, 10)
audio.update(state, viewer: 0, paused: false)
_, looped, radar = program.sounds.find { |asset, _, _| asset == 'deathmatch_radar' }
assert(!looped, 'The short original target ping loops continuously instead of pulsing')
radar.pause
clock.now = 0.2
audio.tick
assert(radar.plays == 1 && !radar.playing?, 'A finished ping immediately restarts before its pulse interval')
clock.now = 19 * 0.016
audio.tick
assert(radar.plays == 2, 'The next original-cadence ping did not sound')
clock.now = 9.0
audio.tick
assert(radar.plays == 3, 'A stalled UI replayed a backlog of radar pulses')
audio.silence
clock.now = 10.0
audio.tick
assert(radar.plays == 3 && !radar.playing?, 'Silenced radar timer revived a stale target')
audio.update(state, viewer: 0, paused: false)
radar = program.sounds.reverse.find { |asset, _, sound| asset == 'deathmatch_radar' && !sound.closed }.last
assert(radar.plays == 1, 'Reacquisition did not give immediate target feedback on its new voice')
audio.close
puts 'PASS bounded non-looping target-ping cadence, natural end, long UI stall, silence and reacquisition'
