require_relative '../../../lib/deathmatch/audio'
require_relative '../../support/deathmatch_audio'

def assert(value, message)
  raise message unless value
end

class Audio3DEffect
  class << self
    attr_accessor :ready
    def load = ready
  end
end
Audio3DEffect.ready = true

class BiquadFilterEffect
  def self.available? = true
  attr_accessor :center, :enabled
  def initialize(filter:, center:, enabled:)
    @filter, @center, @enabled = filter, center, enabled
  end
end

class GlideSoundProbe < RadarSoundProbe
  attr_reader :spatial_position, :positions
  def initialize(position)
    super()
    @spatial_position, @positions = position, []
  end
  def spatial? = true
  def spatial_position=(value)
    @spatial_position = value
    @positions << value
  end
  def effect_add(_effect); end
  def stop; @playing = false; end
  def finished? = !!@closed
end

class GlideProgramProbe < RadarProgramProbe
  def create_sound_from_asset(asset, loop:)
    sound = RadarSoundProbe.new
    @sounds << [asset, loop, sound]
    sound
  end
  def create_spatial_sound_from_asset(asset, position:, loop:)
    sound = GlideSoundProbe.new(position)
    @sounds << [asset, loop, sound]
    sound
  end
  private
  def deathmatch_hrtf? = true
end

def snapshot(effects, other)
  {'p' => [[4.0, 4.0, 0.0, 100, 50, 0, 0, 0, 0, 0, 0, 0, 0, 2, 529],
    [*other, 0.0, 100, 50, 0, 0, 0, 0, 0, 0, 0, 0, 2, 529]], 'fx' => effects}
end

def angle(a, b)
  Math.acos(a.zip(b).sum { |x, y| x * y }.clamp(-1.0, 1.0)) * 180.0 / Math::PI
end

def heard(audio, program, effects, other)
  audio.update(snapshot(effects, other), viewer: 0, paused: false)
  program.sounds.reverse.find { |name, _, _| name == 'deathmatch_step_20_1' || name == 'deathmatch_shot' }.last
end

now = 0.0
program = GlideProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program, clock: -> { now })
audio.load
far = heard(audio, program, [[1, 'shot', 1, 4.0, 12.0, nil]], [4.0, 12.0])
x, y, z = far.spatial_position
assert(x.abs < 1e-9 && y.abs < 1e-9 && (z + 1.0).abs < 1e-9, "A source 8 units ahead is not straight ahead: #{far.spatial_position}")
near = heard(audio, program, [[2, 'shot', 1, 4.0, 4.5, nil]], [4.0, 4.5])
assert(near.spatial_position[1] > 0.5, "A source half a unit away is not drawn towards the centre: #{near.spatial_position}")
plain = [0.0, 0.0, -1.0]
side = [1.0 / Math.hypot(1.0, 0.5), 0.0, -0.5 / Math.hypot(1.0, 0.5)]
lifted = ->(r, f) { d = Math.hypot(r, f); l = 0.75 * (1 - d / 3.0); v = [r / d * (1 - l), l, -f / d * (1 - l)]; m = Math.sqrt(v.sum { |c| c * c }); v.map { |c| c / m } }
assert(angle(lifted.(0, 0.5), lifted.(1.0, 0.5)) < angle(plain, side) * 0.7, 'Near-field lift does not shrink the jump of a one-unit sidestep')
puts "PASS near field: a one-unit sidestep half a unit ahead moves #{angle(lifted.(0, 0.5), lifted.(1.0, 0.5)).round(1)} degrees instead of #{angle(plain, side).round(1)}; 8 units away is unchanged"

now = 10.0
voice = heard(audio, program, [[3, 'shot', 1, 4.0, 8.0, nil]], [4.0, 8.0])
start = voice.spatial_position
assert(angle(start, plain) < 1e-6, 'New sound did not start at its exact direction')
audio.instance_variable_get(:@sources)[[1, 'deathmatch_shot']] = [8.0, 4.0, 'shot']
now = 10.01
audio.tick
mid = voice.spatial_position
target = [1.0, 0.0, 0.0]
assert(angle(mid, plain) > 5 && angle(mid, target) > 5, "Direction jumped instead of gliding: #{mid}")
now = 10.06
audio.tick
assert(angle(voice.spatial_position, target) < 1e-6, "Direction did not reach the target within 50 ms: #{voice.spatial_position}")
puts "PASS glide: after 10 ms the shot is #{angle(mid, plain).round(1)} degrees on its way and reaches the new direction within 50 ms"

restarted = heard(audio, program, [[4, 'shot', 1, 4.0, 8.0, nil]], [4.0, 8.0])
assert(restarted.equal?(voice) && angle(restarted.spatial_position, plain) < 1e-6, 'A restarted sound glided from its previous position')
audio.close
puts 'PASS a newly triggered sound always starts at its exact direction'
