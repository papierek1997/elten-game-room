require_relative '../../../lib/deathmatch/audio'
require_relative '../../../test/support/deathmatch_audio'

def assert(value, message)
  raise message unless value
end

def snapshot(effects = [])
  {'p' => [[4.0, 4.0, 0.0, 100, 12, 0, 0, 0, 0, 0],
           [7.0, 4.0, 0.0, 100, 12, 0, 0, 0, 0, 0]], 'fx' => effects}
end

def played(program, asset)
  program.sounds.select { |name, _, sound| name == asset && sound.plays > 0 }.map(&:last)
end

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
audio.update(snapshot([[1, 'boundary', 0, 4.0, 4.0, nil]]), viewer: 0, paused: false)
wall = played(program, 'deathmatch_boundary').first
assert(wall && wall.playing? && wall.volume > 0 && wall.pan == 0.0,
  'The local player cannot hear a centered boundary cue')
audio.update(snapshot([[2, 'bump', 0, 4.0, 4.0, nil]]), viewer: 0, paused: false)
assert(played(program, 'deathmatch_bump').length == 1, 'Obstacle collision lost its separate original cue')
plays = wall.plays
audio.update(snapshot([[1, 'boundary', 0, 4.0, 4.0, nil]]), viewer: 0, paused: false)
assert(wall.plays == plays, 'Repeated state replays the boundary cue')
audio.close
assert(program.sounds.all? { |_, _, sound| sound.closed }, 'Boundary/collision sounds leak on close')
puts 'PASS map audio: distinct audible local boundary and collision, deduplication and cleanup'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
assert(program.sounds.length <= 1, 'Audio eagerly loads all effects for all eight players')
8.times do |seat|
  audio.update(snapshot([[seat + 1, 'boundary', seat, 5.0, 5.0, nil]]), viewer: 0, paused: false)
end
assert(played(program, 'deathmatch_boundary').length == 8, 'Lazy effects share a sound handle between players')
count = program.sounds.length
audio.update(snapshot([[9, 'boundary', 0, 5.0, 5.0, nil]]), viewer: 0, paused: false)
assert(program.sounds.length == count, 'An existing effect voice is allocated again')
audio.close
assert(program.managed.sort_by(&:object_id) == program.released.sort_by(&:object_id), 'Lazy voices are not all released')
puts 'PASS map audio: lazy per-player effects and complete ownership cleanup'

class MapAudioFixture
  attr_accessor :tile, :ambient
  attr_reader :lookups
  def wall_distance(*); 1000.0; end
  def initialize(tile)
    @tile, @lookups = tile, []
  end
  def surface_at(x, y)
    @lookups << [x, y]
    @tile
  end
end

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
map = MapAudioFixture.new(2)
assert(audio.respond_to?(:map=), 'Audio has no map contract for surface footsteps')
audio.map = map
audio.update(snapshot([[1, 'step', 0, 6.0, 5.0, nil]]), viewer: 0, paused: false)
step = played(program, 'deathmatch_step_2_2').first
assert(step && step.volume > 0 && step.pan == 0.0, 'Own step does not use the original tile 2 bank')
assert(map.lookups.last == [6.0, 5.0], 'Material is taken from the latest player position instead of the effect coordinate')
map.tile = 36
audio.update(snapshot([[2, 'step', 1, 7.0, 4.0, nil]]), viewer: 0, paused: false)
step = played(program, 'deathmatch_step_21_1').first
assert(step && step.pan > 0, 'Remote step loses its material or spatial placement')
map.tile = 2
audio.update(snapshot([[3, 'land', 0, 6.0, 5.0, nil]]), viewer: 0, paused: false)
assert(played(program, 'deathmatch_step_2_2').sum(&:plays) == 2, 'Landing ignores the destination surface')
[nil, 0, -1, -11, '-', 26, '2', 999].each_with_index do |tile, i|
  map.tile = tile
  audio.update(snapshot([[4 + i, 'step', 0, 4.0, 4.0, nil]]), viewer: 0, paused: false)
end
assert(played(program, 'deathmatch_step_20_1').any? && played(program, 'deathmatch_step_20_2').any?,
  'Unknown or unavailable surface audio does not fall back to the default bank')
audio.map = nil
audio.update(snapshot([[30, 'land', 0, 4.0, 4.0, nil]]), viewer: 0, paused: false)
assert(played(program, 'deathmatch_step_20_2').last.playing?, 'Legacy arena landing missed the remapped fallback')
audio.close
puts 'PASS map audio: tile-specific steps and landing at effect coordinates, spatial sound and explicit fallback'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
map = MapAudioFixture.new(1)
audio.map = map
number = 0
([1] + (2..22).to_a + [36]).each do |tile|
  map.tile = tile
  8.times do |seat|
    2.times do
      number += 1
      audio.update(snapshot([[number, 'step', seat, 5.0, 5.0, nil]]), viewer: 0, paused: false)
    end
  end
  assert(program.sounds.count { |_, _, sound| !sound.closed } <= 17,
    'Crossing surfaces retains more than two footstep voices per player plus one radar')
end
assert(program.released.any?, 'Changing material never retires obsolete footstep voices')
audio.close
audio.close
assert(program.sounds.all? { |_, _, sound| sound.closed }, 'Retired surface handles are leaked')
assert(program.managed.sort_by(&:object_id) == program.released.sort_by(&:object_id), 'Surface voices are double-released or leaked')
puts 'PASS map audio: at most two live step voices per seat across all surfaces, idempotent ownership cleanup'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
map = MapAudioFixture.new(1)
map.ambient = [{asset: 'deathmatch_ambient_sobj1', x: 8.0, y: 4.0},
  {'asset' => 'deathmatch_ambient_sobj1', 'x' => 1.0, 'y' => 4.0}]
audio.map = map
state = snapshot
audio.update(state, viewer: 0, paused: false)
loops = program.sounds.select { |name, _, _| name == 'deathmatch_ambient_sobj1' }
assert(loops.length == 2 && loops.all? { |_, looped, sound| looped && sound.playing? && sound.volume > 0 },
  'Two interpretable ambient objects do not own separate audible loops')
assert(loops.map { |_, _, sound| sound.pan }.min < 0 && loops.map { |_, _, sound| sound.pan }.max > 0,
  'Ambient objects are not placed at their map coordinates')
east = loops.find { |_, _, sound| sound.pan > 0 }.last
near_volume = east.volume
20.times { audio.map = map; audio.update(state, viewer: 0, paused: false); audio.tick }
assert(loops.all? { |_, _, sound| sound.plays == 1 && sound.seeks == 1 }, 'A steady ambience rewinds every frame')
state['p'][0][2] = 180.0
audio.update(state, viewer: 0, paused: false)
assert(east.pan < 0, 'Turning does not rotate an already-playing ambient object')
state['p'][0][0] = -8.0
audio.update(state, viewer: 0, paused: false)
assert(east.volume < near_volume, 'Ambient sound ignores listener distance')
audio.close
assert(program.sounds.all? { |_, _, sound| sound.closed }, 'Ambient handles leak on close')
puts 'PASS map audio: separate positioned ambient loops, stable playback, rotation and attenuation'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
audio.map = map
state = snapshot
stops = {
  'network pause' => -> { audio.update(state, viewer: 0, paused: true) },
  'missing snapshot' => -> { audio.update(nil, viewer: 0, paused: false) },
  'silence' => -> { audio.silence },
  'reset' => -> { audio.reset },
  'pending score commit' => -> { audio.update(state, viewer: 0, paused: false, radar_paused: true) }
}
stops.each do |name, stop|
  audio.update(state, viewer: 0, paused: false)
  assert(played(program, 'deathmatch_ambient_sobj1').any?(&:playing?), "#{name} did not begin with active ambience")
  stop.call
  3.times { audio.tick }
  assert(program.sounds.none? { |_, _, sound| sound.playing? }, "#{name} leaves or revives stale ambient audio")
end
audio.update(state, viewer: 0, paused: false)
ambient = played(program, 'deathmatch_ambient_sobj1').first
volume = ambient.volume
program.gain = 0.5
audio.tick
assert((ambient.volume - volume * 0.5).abs < 0.000001, 'Ambient audio ignores current gain')
program.enabled = false
audio.tick
assert(!ambient.playing?, 'Ambient loops continue running while muted')
program.enabled = true
audio.tick
assert(ambient.playing?, 'Unmuting current ambience does not resume it')
old_sounds = played(program, 'deathmatch_ambient_sobj1')
audio.map = MapAudioFixture.new(1)
audio.tick
assert(old_sounds.all?(&:closed), 'Changing map retains old ambient handles')
audio.map = map
audio.update(state, viewer: 0, paused: false)
audio.close
audio.tick
audio.load
audio.tick
assert(program.sounds.none? { |_, _, sound| sound.playing? }, 'Reload after close revives old-map ambience')
audio.close
assert(program.managed.sort_by(&:object_id) == program.released.sort_by(&:object_id), 'Ambient lifecycle leaks or double-releases handles')
puts 'PASS map audio: ambient pause/resume, mute, pending score, reset, map change and close'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
map = MapAudioFixture.new(1)
map.ambient = 1000.times.map { |i| {asset: 'deathmatch_ambient_sobj1', x: 8.0 + i, y: 4.0} }
audio.map = map
state = snapshot
audio.update(state, viewer: 0, paused: false)
assert(played(program, 'deathmatch_ambient_sobj1').length == 8,
  'Numerous map objects allocate more than the eight nearest ambient voices')
first_voices = played(program, 'deathmatch_ambient_sobj1')
state['p'][0][0] = 500.0
audio.update(state, viewer: 0, paused: false)
assert(first_voices.all?(&:closed), 'Travelling retains obsolete remote ambient voices')
assert(program.sounds.count { |_, _, sound| !sound.closed } == 8, 'Travelling grows the ambient voice pool')
state['p'][0][0] = 2000.0
audio.update(state, viewer: 0, paused: false)
assert(program.sounds.none? { |_, _, sound| !sound.closed }, 'Out-of-range ambience or radar still holds decoder handles')
audio.close
puts 'PASS map audio: bounded eight nearest ambient voices and distance culling on large maps'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
map = MapAudioFixture.new(1)
map.ambient = [nil, {}, {asset: '../unregistered', x: 4.0, y: 4.0},
  {asset: 'deathmatch_ambient_sobj1', x: Float::NAN, y: 4.0},
  {asset: 'deathmatch_ambient_sobj1', x: '4', y: 4.0},
  {asset: 'deathmatch_ambient_sobj1', x: 4.0, y: Float::INFINITY},
  {asset: 'deathmatch_ambient_airloop', x: 4.0, y: 4.0}]
audio.map = map
audio.update(snapshot, viewer: 0, paused: false)
assert(program.sounds.map(&:first).sort == %w[deathmatch_ambient_airloop deathmatch_radar],
  'Uninterpretable ambient data creates arbitrary or invalid sound sources')
audio.close
puts 'PASS map audio: unknown assets and malformed ambient coordinates are ignored'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
audio.map = map
audio.update(snapshot, viewer: 0, paused: false)
audio.close
count = program.sounds.length
audio.update(snapshot([[99, 'boundary', 0, 4.0, 4.0, nil]]), viewer: 0, paused: false)
audio.tick
assert(program.sounds.length == count && program.sounds.all? { |_, _, sound| sound.closed },
  'A delayed update after close allocates and plays new sounds')
puts 'PASS map audio: delayed updates after close cannot recreate sound handles'

require_relative '../../../lib/deathmatch/maps'
def radar_map(blocked)
  tiles = Array.new(100, '1')
  tiles[4 * 10 + 6] = '0' if blocked
  GameRoomDeathmatch::Maps::Map.new(id: 'audio_contract', name: 'Audio contract', width: 10, height: 10,
    tile_runs: tiles.chunk(&:itself).map { |tile, run| [tile, run.length] },
    ambient: [], entities: [], doors: [], warnings: [])
end
program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
state = snapshot
state['p'][1][0, 2] = [4.0, 8.0]
audio.map = radar_map(false)
audio.update(state, viewer: 0, paused: false)
radar = played(program, 'deathmatch_target_lock').first
assert(radar && radar.playing?, 'A clear map aim path does not acquire the target')
audio.map = radar_map(true)
audio.update(state, viewer: 0, paused: false)
assert(!radar.playing?, 'Radar ignores map tile walls and announces a blocked target')
audio.close
puts 'PASS map audio: radar uses the real map wall geometry through Engine targeting'

program = RadarProgramProbe.new
map = GameRoomDeathmatch::Maps.fetch('rtr_tutorial')
engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
engine.players.first.angle = 180.0
engine.step(0.3, inputs: {0 => {forward: 1}})
assert(engine.snapshot['fx'].any? { |fx| fx[1] == 'bump' }, 'original tutorial wall collision was not exercised')
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
audio.map = map
audio.update(engine.snapshot, viewer: 0, paused: false)
assert(played(program, 'deathmatch_boundary').any? { |sound| sound.playing? && sound.volume > 0 },
  'RTR tile wall did not play the original Steps/Wall recording')
audio.close
puts 'PASS map audio: actual tutorial wall collision uses original wall audio'

extra_ambient = %w[birdsoutside ventil alarm2 scifi1 siren1 marching1 alarm1 farfclub nearaclub inclub
  jb2 fdoor1 jb1 jm1 jmbath bdoor1 crowd1 400].map { |id| "deathmatch_ambient_#{id}" }
program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
extra_ambient.each do |asset|
  map = MapAudioFixture.new(1)
  map.ambient = [{asset: asset, x: 4.0, y: 4.0}]
  audio.map = map
  audio.update(snapshot, viewer: 0, paused: false)
  assert(played(program, asset).any?(&:playing?), "Verified original type-4 loop is not supported: #{asset}")
end
audio.close
puts 'PASS map audio: all additional map type-4 IDs with original loop recordings are supported'

new_assets = ['deathmatch_boundary'] + (2..22).flat_map { |tile| (1..2).map { |v| "deathmatch_step_#{tile}_#{v}" } } +
  %w[deathmatch_step_36_1 deathmatch_step_36_2 deathmatch_ambient_airloop] +
  (1..9).map { |id| "deathmatch_ambient_sobj#{id}" } + extra_ambient
new_assets.each do |asset|
  assert(GameRoomDeathmatch::Audio::ASSETS.include?(asset), "#{asset} is not declared for integration")
  path = File.expand_path("../../../Audio/#{asset}.opus", __dir__)
  assert(File.file?(path), "Original-source asset is missing: #{asset}")
  header = defined?(BinaryRulesLoad) ? BinaryRulesLoad.read(path).byteslice(0, 128) : File.binread(path, 128)
  head = header.index('OpusHead')
  assert(header.start_with?('OggS') && head, "#{asset} is not Ogg Opus")
  assert(header.getbyte(head + 9) == 1, "#{asset} is not positional mono")
  assert(header.byteslice(head + 12, 4).unpack1('V') == 48_000, "#{asset} was not authored at 48 kHz")
end
puts "PASS map audio: #{new_assets.length} declared original-source assets, mono Ogg Opus at 48 kHz"
