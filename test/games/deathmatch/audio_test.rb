require_relative '../../support/ui'
path = File.expand_path('../../../lib/deathmatch/audio.rb', __dir__)
require_relative '../../../lib/deathmatch/audio' if File.file?(path)
def assert(value, message); raise message unless value; end
assert(defined?(GameRoomDeathmatch::Audio), 'Deathmatch has no positional audio')
class DeathmatchSoundProbe
  attr_accessor :volume, :pan, :frequency, :position
  attr_reader :plays, :paused, :closed
  def initialize; @frequency = 48000; @plays = 0; end
  def play; @plays += 1; @paused = false; end
  def pause; @paused = true; end
  def playing?; @plays > 0 && !@paused && !@closed; end
  def close; @closed = true; end
end
class DeathmatchAudioProgram
  attr_reader :sounds
  def initialize; @sounds = []; end
  def create_sound_from_asset(name, **_options)
    sound = DeathmatchSoundProbe.new
    @sounds << [name, sound]
    sound
  end
  def manage(_sound); end
  def release(_sound); end
  def sound_volume; 80; end
end
program = DeathmatchAudioProgram.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
snapshot = {'p' => [[5, 5, 0, 100, 12, 0, 0, 0, 0, 0], [9, 5, 0, 100, 12, 0, 0, 0, 0, 0]],
  'fx' => [[1, 'shot', 1, 9, 5, nil]], 'k' => 0}
audio.update(snapshot, viewer: 0, paused: false)
shot = program.sounds.select { |name, sound| name == 'deathmatch_shot' && sound.plays > 0 }.first&.last
assert(shot && shot.pan > 0, 'A shot to the right is not heard on the right')
plays = program.sounds.sum { |_, sound| sound.plays }
audio.update(snapshot, viewer: 0, paused: false)
assert(program.sounds.sum { |_, sound| sound.plays } == plays, 'Repeated snapshot replays old gunfire')
near_volume = shot.volume
snapshot['p'][0][2] = 180
audio.update(snapshot, viewer: 0, paused: false)
assert(shot.pan < 0, 'Turning around does not rotate an already-playing shot')
snapshot['p'][0][0] = 0
audio.update(snapshot, viewer: 0, paused: false)
assert(shot.volume < near_volume, 'Distance does not attenuate sound')
snapshot['fx'] = [[2, 'shot', 0, 0, 5, nil]]
audio.update(snapshot, viewer: 0, paused: false)
assert(program.sounds.count { |name, sound| name == 'deathmatch_shot' && sound.plays > 0 } == 2,
  'One player firing replaces another player sound handle')
audio.update(snapshot, viewer: 0, paused: true)
assert(program.sounds.all? { |_, sound| !sound.playing? }, 'Network pause leaves gameplay audio ringing')
audio.close
assert(program.sounds.all? { |_, sound| sound.closed }, 'Closing leaks audio handles')
puts 'PASS deathmatch audio: positioning, rotation, attenuation, per-player voices, deduplication and cleanup'
