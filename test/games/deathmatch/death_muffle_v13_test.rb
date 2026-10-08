require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'

class BiquadFilterEffect
  attr_accessor :center, :enabled
  def self.available?; true; end
  def initialize(filter:, center:, enabled:); @center, @enabled = center, enabled; end
end
class MuffleSound < RadarSoundProbe
  attr_reader :effects
  def effect_add(effect); (@effects ||= []) << effect; end
end
class MuffleProgram < RadarProgramProbe
  def create_sound_from_asset(asset, loop:)
    sound = MuffleSound.new
    @sounds << [asset, loop, sound]
    sound
  end
end
def assert(value, message); raise message unless value; end
def near(actual, expected, message)
  assert((actual - expected).abs < 0.00001, "#{message}: #{actual} != #{expected}")
end
now = 0.0
program = MuffleProgram.new
audio = GameRoomDeathmatch::Audio.new(program, clock: -> { now })
audio.load
engine = GameRoomDeathmatch::Engine.new(player_count: 2)
snapshot = engine.snapshot
snapshot['p'].each { |p| p[0], p[1], p[2] = 4, 4, 0 }
snapshot['fx'] = [[1, 'shot', 1, 4, 4, nil]]
audio.update(snapshot, viewer: 0, paused: false)
shot = program.sounds.find { |id, _, _| id == 'deathmatch_shot' }.last
near(shot.volume, 1.0, 'Living world volume')
snapshot['p'][0][3] = 0
snapshot['fx'] << [2, 'death', 0, 4, 4, nil]
audio.update(snapshot, viewer: 0, paused: false)
death = program.sounds.find { |id, _, _| id == 'deathmatch_death' }.last
near(death.volume, 0.65, 'Own death was attenuated')
now = 0.125
audio.tick
near(shot.volume, 0.65, 'Half of death fade-in')
now = 0.25
audio.tick
near(shot.volume, 0.3, 'Dead world gain')
assert(shot.effects.length == 1, 'Death stacked another filter')
near(shot.effects.first.center, 500.0, 'Death low-pass')
near(death.volume, 0.65, 'Own death tail was muffled')
assert(death.effects.to_a.none?(&:enabled), 'Own death filter enabled')
audio.define_singleton_method(:occlusion_cutoff) { |*_| 450.0 }
audio.tick
near(shot.effects.first.center, 450.0, 'Muffle raised a lower occlusion cutoff')
audio.define_singleton_method(:occlusion_cutoff) { |*_| 2800.0 }
audio.tick
near(shot.effects.first.center, 500.0, 'Muffle did not override higher occlusion')
snapshot['p'][0][3] = 100
audio.update(snapshot, viewer: 0, paused: false)
now = 0.4
audio.tick
near(shot.volume, 0.65, 'Half of respawn fade-out')
now = 0.55
audio.tick
near(shot.volume, 1.0, 'Respawn world restoration')
near(shot.effects.first.center, 2800.0, 'Respawn restored occlusion')
assert(shot.effects.length == 1, 'Respawn duplicated the filter')
audio.reset
snapshot['fx'] = [[1, 'shot', 1, 4, 4, nil]]
audio.update(snapshot, viewer: nil, paused: false)
near(shot.volume, 1.0, 'Observer/rematch inherited death gain')
audio.close
puts 'PASS death gain/cutoff, in/out ramps, unmuffled own death, min occlusion, single filter and observer/reset'

now = 0.0
program = MuffleProgram.new
audio = GameRoomDeathmatch::Audio.new(program, clock: -> { now })
audio.load
audio.instance_variable_set(:@ambient_entries, [['deathmatch_ambient_airloop', 4, 4]])
audio.instance_variable_set(:@door_entries, [['rtr_door_default_loop', 4, 4]])
snapshot['p'][0][3] = 100
snapshot['fx'] = %w[step shot ricochet health_take loot_spawn death].each_with_index.map do |kind, index|
  [index + 1, kind, 1, 4, 4, kind == 'ricochet' ? 1 : nil]
end
audio.update(snapshot, viewer: 0, paused: false)
world = program.sounds.select { |id, _, sound| sound.playing? && id != 'deathmatch_radar' }.to_h { |id, _, sound| [id, [sound, sound.volume]] }
assert(world.length == 8, "World fixture did not play every expected effect/loop: #{world.keys}")
snapshot['p'][0][3] = 0
audio.update(snapshot, viewer: 0, paused: false)
15.times { now += 0.02; audio.tick }
assert(program.sounds.none? { |id, _, sound| id == 'deathmatch_radar' && sound.playing? }, 'Dead viewer retained radar')
world.each do |id, (sound, level)|
  near(sound.volume, level * 0.3, "Dead #{id}")
  assert(sound.effects.length == 1, "#{id} stacked filters")
  near(sound.effects.first.center, 500.0, "#{id} final cutoff after small ramp steps")
end
assert(!audio.locate(1), 'Dead viewer could play the locator')
snapshot['p'][0][3] = 100
audio.update(snapshot, viewer: 0, paused: false)
16.times { now += 0.02; audio.tick }
world.each do |id, (sound, level)|
  near(sound.volume, level, "Restored #{id}")
  assert(!sound.effects.first.enabled, "#{id} retained the death filter")
end
bad = world.values.first.first
bad.effects.first.define_singleton_method(:center=) { |_| raise 'unavailable native filter' }
snapshot['p'][0][3] = 0
audio.update(snapshot, viewer: 0, paused: false)
20.times { now += 0.02; audio.tick }
assert(bad.effects.length == 1, 'Failed native filter accumulated replacement filters')
audio.close
assert(program.sounds.all? { |_, _, sound| sound.closed }, 'Muffled voices leaked on close')
puts 'PASS footsteps/shots/ricochets/presents/other death/doors/ambience, exact ramp endpoint, locator silence and bounded filter failure'
