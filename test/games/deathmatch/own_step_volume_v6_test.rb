require_relative '../../../lib/deathmatch/audio'
require_relative '../../support/deathmatch_audio'

def assert(value, message)
  raise message unless value
end

def near(expected, actual, message)
  assert(actual.is_a?(Numeric) && (actual - expected).abs < 1e-6, "#{message}: expected #{expected}, got #{actual.inspect}")
end

class Audio3DEffect
  class << self
    attr_accessor :ready
    def load = ready
  end
end
Audio3DEffect.ready = true

class OwnStepSpatialProbe < RadarSoundProbe
  attr_reader :spatial_position
  def initialize(position)
    super()
    @spatial_position, @pan = position, 0.0
  end
  def spatial? = true
  def spatial_position=(value)
    @spatial_position = value
  end
  def stop; @playing = false; end
  def finished? = !!@closed
end

class OwnStepSpatialProgram < RadarProgramProbe
  def create_spatial_sound_from_asset(asset, position:, loop:)
    sound = OwnStepSpatialProbe.new(position)
    @sounds << [asset, loop, sound]
    sound
  end
  private
  def deathmatch_hrtf? = true
end

class OwnStepMap
  def initialize(tile) = @tile = tile
  def surface_at(_x, _y) = @tile
  def wall_distance(*) = 1000.0
end

V5_OWN_STEP = 0.65 * 0.4
OWN_STEP = V5_OWN_STEP * 1.2
REMOTE_STEP = 1.0 - 3.0 / 30

def snapshot(effects)
  {'p' => [[4.0, 4.0, 0.0, 100, 12, 0, 0, 0, 0, 0],
           [7.0, 4.0, 0.0, 100, 12, 0, 0, 0, 0, 0]], 'fx' => effects}
end

def played(program, asset)
  program.sounds.select { |name, _, sound| name == asset && sound.plays > 0 }.map(&:last)
end

near(0.312, OWN_STEP, 'The v6 own-step target is not 20% above the v5 level')

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
audio.update(snapshot([[1, 'step', 0, 4.0, 4.0, nil]]), viewer: 0, paused: false)
own = played(program, 'deathmatch_step_20_2').last
near(OWN_STEP, own&.volume, 'Own footstep is not 20% louder than in v5')
assert(own.pan.zero?, 'Own footstep is no longer centred')
audio.update(snapshot([[2, 'step', 0, 4.0, 4.0, nil]]), viewer: 0, paused: false)
near(OWN_STEP, played(program, 'deathmatch_step_20_1').last&.volume, 'The other own-footstep variant is not 20% louder')
audio.tick
near(OWN_STEP, own.volume, 'Remixing a playing own footstep lost the boost')
audio.update(snapshot([[3, 'step', 1, 7.0, 4.0, nil]]), viewer: 0, paused: false)
remote = played(program, 'deathmatch_step_20_2').find { |sound| !sound.equal?(own) }
near(REMOTE_STEP, remote&.volume, "Another player's footstep changed level")
assert(remote.pan > 0, "Another player's footstep lost its direction")
audio.update(snapshot([[4, 'land', 0, 4.0, 4.0, nil]]), viewer: 0, paused: false)
near(0.65, own.volume, 'Own landing level changed')
audio.close
puts 'PASS own footsteps 20% louder (0.26 -> 0.312) for both variants and after remixing; remote steps and own landing unchanged'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = OwnStepMap.new(2)
audio.load
audio.update(snapshot([[1, 'step', 0, 4.0, 4.0, nil], [2, 'step', 1, 7.0, 4.0, nil]]), viewer: 0, paused: false)
surface = played(program, 'deathmatch_step_2_2')
near(OWN_STEP, surface.first&.volume, 'Own footstep on a map surface is not 20% louder')
near(REMOTE_STEP, played(program, 'deathmatch_step_2_1').first&.volume, "Another player's surface footstep changed level")
audio.close
program = RadarProgramProbe.new
program.gain = 0.5
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
audio.update(snapshot([[1, 'step', 0, 4.0, 4.0, nil]]), viewer: 0, paused: false)
near(OWN_STEP * 0.5, played(program, 'deathmatch_step_20_2').last&.volume, 'Own footstep ignores the Game Room sound volume')
audio.close
puts 'PASS own surface footsteps boosted, remote surface steps unchanged, Game Room volume still applied'

program = OwnStepSpatialProgram.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
assert(audio.hrtf?, 'HRTF probe is not active')
audio.update(snapshot([[1, 'step', 0, 4.0, 4.0, nil], [2, 'step', 1, 7.0, 4.0, nil]]), viewer: 0, paused: false)
own = played(program, 'deathmatch_step_20_2').first
remote = played(program, 'deathmatch_step_20_1').first
assert(own && !own.is_a?(OwnStepSpatialProbe), 'Own footstep became an HRTF voice')
near(OWN_STEP, own.volume, 'Own footstep is not 20% louder with HRTF on')
assert(remote.is_a?(OwnStepSpatialProbe), "Another player's footstep is not an HRTF voice")
near(REMOTE_STEP, remote.volume, "Another player's HRTF footstep changed level")
assert(audio.toggle_hrtf == :off && audio.toggle_hrtf == :on, 'HRTF toggle probe failed')
audio.update(snapshot([[3, 'step', 0, 4.0, 4.0, nil]]), viewer: 0, paused: false)
rebuilt = played(program, 'deathmatch_step_20_2').last
assert(rebuilt && !rebuilt.equal?(own) && !rebuilt.is_a?(OwnStepSpatialProbe), 'Own footstep after an HRTF toggle is not a fresh centred voice')
near(OWN_STEP, rebuilt.volume, 'Own footstep lost the boost after toggling HRTF')
audio.close
puts 'PASS HRTF on: own footsteps stay centred and boosted, remote HRTF footsteps unchanged, boost kept after toggling HRTF'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
audio.update(snapshot([[1, 'step', 1, 7.0, 4.0, nil], [2, 'step', 0, 4.0, 4.0, nil]]), viewer: 1, paused: false)
near(OWN_STEP, played(program, 'deathmatch_step_20_2').first&.volume, 'Own footstep of a non-first seat is not boosted')
near(REMOTE_STEP, played(program, 'deathmatch_step_20_1').first&.volume, "Seat 0 footstep heard by seat 1 changed level")
audio.update(snapshot([[3, 'shot', 1, 7.0, 4.0, nil]]), viewer: 1, paused: false)
near(0.65, played(program, 'deathmatch_shot').first&.volume, 'Own shot level changed')
audio.close
program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
audio.update(snapshot([[1, 'step', 0, 4.0, 4.0, nil], [2, 'step', 1, 7.0, 4.0, nil]]), viewer: nil, paused: false)
near(1.0, played(program, 'deathmatch_step_20_2').first&.volume, 'An observer hears a boosted player footstep')
near(REMOTE_STEP, played(program, 'deathmatch_step_20_1').first&.volume, 'An observer hears another footstep at a changed level')
audio.close
puts 'PASS ownership: non-first seat boosted, other seats and own shot unchanged, observers get no own-step boost'
