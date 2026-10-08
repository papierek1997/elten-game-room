require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/maps'
require_relative '../../../lib/deathmatch/doors'
require_relative '../../../lib/deathmatch/occlusion'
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

class SpatialSoundProbe < RadarSoundProbe
  attr_reader :spatial_position, :effects, :stops
  attr_writer :finished
  def initialize(position)
    super()
    @spatial_position, @effects, @stops, @pan = position, [], 0, 0.0
  end
  def spatial? = true
  def spatial_position=(value)
    @spatial_position = value
  end
  def effect_add(effect) = @effects << effect
  def stop; @stops += 1; @playing = false; end
  def finished? = !!@finished || !!@closed
end

class PlainSoundProbe < RadarSoundProbe
  attr_reader :effects
  def initialize
    super
    @effects = []
  end
  def effect_add(effect) = @effects << effect
end

class SpatialProgramProbe < RadarProgramProbe
  attr_accessor :hrtf_setting
  attr_reader :saved
  def initialize
    super
    @saved = []
    @hrtf_setting = true
  end
  def create_sound_from_asset(asset, loop:)
    sound = PlainSoundProbe.new
    @sounds << [asset, loop, sound]
    sound
  end
  def create_spatial_sound_from_asset(asset, position:, loop:)
    sound = SpatialSoundProbe.new(position)
    @sounds << [asset, loop, sound]
    sound
  end
  private
  def deathmatch_hrtf? = @hrtf_setting
  def save_deathmatch_hrtf(value) = @saved << value
end

def grid_map(width, height, walls: [], doors: [])
  runs = []
  (0...width).each do |x|
    (0...height).each do |y|
      token = walls.include?([x, y]) ? '0' : (doors.include?([x, y]) ? '-1' : '1')
      runs.last && runs.last[0] == token ? runs.last[1] += 1 : runs << [token, 1]
    end
  end
  GameRoomDeathmatch::Maps::Map.new(id: 'occlusion', name: 'Occlusion', width: width, height: height,
    tile_runs: runs, doors: [], loot_header: '0', ambient: [], entities: [], warnings: [])
end

def snapshot(effects = [], listener: [4.0, 4.0, 0.0], other: [9.0, 4.0], doors: nil)
  state = {'p' => [[*listener, 100, 50, 0, 0, 0, 0, 0, 0, 0, 0, 2, 529],
    [*other, 0.0, 100, 50, 0, 0, 0, 0, 0, 0, 0, 0, 2, 529]], 'fx' => effects}
  state['d'] = doors if doors
  state
end

def last_voice(program, asset)
  program.sounds.reverse.find { |name, _, _| name == asset }&.last
end

open_map = grid_map(20, 10)
column = (0...10).map { |y| [6, y] }
walled = grid_map(20, 10, walls: column)
occ = GameRoomDeathmatch::Occlusion.new(walled, GameRoomDeathmatch::Doors.new(walled))
assert(occ.measure(4.0, 4.0, 9.0, 4.0).between?(0.99, 1.01), 'One wall cell on a straight line is not one unit')
assert(occ.measure(4.0, 4.0, 5.0, 4.0).zero?, 'Clear line reports an obstacle')
assert(occ.measure(9.0, 4.0, 4.0, 4.0).between?(0.99, 1.01), 'Occlusion is not symmetric')
thick = grid_map(20, 10, walls: column + (0...10).map { |y| [7, y] })
assert(GameRoomDeathmatch::Occlusion.new(thick, nil).measure(4.0, 4.0, 9.0, 4.0).between?(1.99, 2.01), 'Thicker wall does not add units')
diagonal = GameRoomDeathmatch::Occlusion.new(walled, nil).measure(4.0, 2.0, 9.0, 6.0)
assert(diagonal > 1.0 && diagonal < 1.7, 'Diagonal path length through a wall is wrong')
edge = grid_map(20, 10, walls: [[6, 0]])
assert(GameRoomDeathmatch::Occlusion.new(edge, nil).measure(4.0, 3.0, 9.0, 3.0).zero?, 'Unrelated wall blocks a clear line')
assert(GameRoomDeathmatch::Occlusion.new(walled, nil).measure(6.0, 4.0, 9.0, 4.0).zero?, 'Source inside its own wall cell is muffled by that cell')
door_map = grid_map(20, 10, doors: [[6, 4]])
doors = GameRoomDeathmatch::Doors.new(door_map)
door_occ = GameRoomDeathmatch::Occlusion.new(door_map, doors)
closed = door_occ.units(4.0, 4.0, 9.0, 4.0, doors.state)
assert(closed == GameRoomDeathmatch::Occlusion::DOOR_UNITS, 'Closed door does not partially block sound')
doors.enter(6.0, 4.0)
assert(door_occ.units(4.0, 4.0, 9.0, 4.0, doors.state).zero?, 'Open door still blocks sound or cache ignores door state')
legacy = GameRoomDeathmatch::Occlusion.new(GameRoomDeathmatch::Maps.fetch('arena'), nil)
assert(legacy.measure(8.0, 8.0, 12.0, 8.0).between?(1.99, 2.01), 'Legacy pillar does not occlude')
assert(legacy.measure(8.0, 5.0, 12.0, 5.0).zero?, 'Legacy line beside the pillar is occluded')
nil_map = GameRoomDeathmatch::Occlusion.new(nil, nil, pillars: GameRoomDeathmatch::Engine::PILLARS)
assert(nil_map.measure(8.0, 8.0, 12.0, 8.0).between?(1.99, 2.01), 'Mapless arena does not use the engine pillars')
assert(occ.units(Float::NAN, 1.0, 2.0, 3.0).zero?, 'Non-finite coordinates are not neutral')
puts 'PASS occlusion geometry: walls, thickness, diagonal length, doors, legacy pillars and neutral inputs'

program = SpatialProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = open_map
audio.load
assert(audio.hrtf?, 'HRTF is not enabled by default when the host supports it')
audio.update(snapshot([[1, 'shot', 1, 9.0, 4.0, nil]]), viewer: 0, paused: false)
clear_shot = last_voice(program, 'deathmatch_shot')
assert(clear_shot.is_a?(SpatialSoundProbe) && clear_shot.plays == 1, 'Remote shot is not an HRTF voice')
assert(clear_shot.stops == 1 && clear_shot.seeks.zero?, 'HRTF voice restart does not reset its effect pipeline')
x, y, z = clear_shot.spatial_position
assert(x > 0.99 && y.zero? && z.abs < 1e-9, 'East source for a north-facing listener is not to the right')
assert(clear_shot.pan.zero? && clear_shot.frequency == 48_000, 'HRTF voice still uses stereo pan or pitch as a direction cue')
filter = clear_shot.effects.first
assert(filter.is_a?(BiquadFilterEffect) && filter.enabled == false, 'Clear line muffles the shot')
clear_volume = clear_shot.volume
audio.update(snapshot([[2, 'shot', 0, 4.0, 4.0, nil]]), viewer: 0, paused: false)
own = program.sounds.select { |name, _, _| name == 'deathmatch_shot' }.map(&:last).find { |sound| sound.is_a?(PlainSoundProbe) }
assert(own && own.effects.empty? && own.pan.zero?, 'Own shot is spatialised or filtered')
audio.update(snapshot([[3, 'shot', 1, 4.0, 1.0, nil]]), viewer: 0, paused: false)
_, _, rear_z = clear_shot.spatial_position
assert(rear_z > 0.99, 'Source behind the listener is not placed behind in HRTF coordinates')
assert(filter.enabled && filter.center <= GameRoomDeathmatch::SpatialAudio::REAR_CUTOFF, 'Rear HRTF source lacks the gentle rear cue')
assert(clear_shot.frequency == 48_000, 'Rear HRTF source is pitched down')
audio.close
puts 'PASS HRTF voices: remote placement, own sounds centred, stop-based restart and rear cue without pitch'

program = SpatialProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = walled
audio.load
audio.update(snapshot([[1, 'shot', 1, 9.0, 4.0, nil]]), viewer: 0, paused: false)
blocked = last_voice(program, 'deathmatch_shot')
wall_ratio = blocked.volume / clear_volume
assert((wall_ratio - 0.75).abs < 1e-9, "One wall does not leave 75% of the volume: #{wall_ratio}")
blocked_filter = blocked.effects.first
assert(blocked_filter.enabled && (blocked_filter.center - 1400.0).abs < 1e-9, "One wall changed the low-pass cutoff: #{blocked_filter.center}")
audio.update(snapshot([[2, 'shot', 1, 9.0, 4.0, nil]], listener: [9.0, 2.0, 0.0]), viewer: 0, paused: false)
assert(!blocked_filter.enabled, 'Muffling is not removed when the wall no longer separates the players')
audio.close
program = SpatialProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = thick
audio.load
audio.update(snapshot([[1, 'shot', 1, 9.0, 4.0, nil]]), viewer: 0, paused: false)
thick_voice = last_voice(program, 'deathmatch_shot')
thick_ratio = thick_voice.volume / clear_volume
assert((thick_ratio - 0.5625).abs < 1e-9 && thick_ratio < wall_ratio, "A two-cell wall does not muffle more than one wall: #{thick_ratio}")
assert(thick_voice.effects.first.enabled && (thick_voice.effects.first.center - 2800.0 / 3).abs < 1e-9, "A thick wall changed the low-pass cutoff: #{thick_voice.effects.first.center}")
audio.close
assert(audio.send(:occlusion_gain, 40.0) == 0.15 && GameRoomDeathmatch::SpatialAudio::OCCLUSION_GAIN_FLOOR == 0.15, 'Many walls do not stop at the 15% floor')
assert(audio.send(:occlusion_gain, 0.0) == 1.0, 'A clear line is quieter')
program = SpatialProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = open_map
audio.define_singleton_method(:occlusion_units) { |*_args| 40.0 }
audio.load
audio.update(snapshot([[1, 'shot', 1, 9.0, 4.0, nil]]), viewer: 0, paused: false)
buried = last_voice(program, 'deathmatch_shot')
assert(buried.volume > 0 && (buried.volume / clear_volume - 0.15).abs < 1e-9, "Many walls silence the shot: #{buried.volume / clear_volume}")
assert(buried.effects.first.enabled && (buried.effects.first.center - GameRoomDeathmatch::SpatialAudio::OCCLUSION_CUTOFF_FLOOR).abs < 1e-9, 'Many walls changed the low-pass floor')
audio.close
units = []
probe = GameRoomDeathmatch::Audio.new(program)
probe.define_singleton_method(:occlusion_units) { |*args| units << args; 3.0 }
probe.map = walled
probe.load
probe.update(snapshot(listener: [4.0, 4.0, 90.0], other: [5.0, 4.0]), viewer: 0, paused: false)
radar = last_voice(program, 'deathmatch_target_lock')
assert(radar.plays >= 1 && !radar.effects.first.enabled, 'Radar is muffled although it is an information cue')
assert(probe.locate(1) && !last_voice(program, 'deathmatch_locate').effects.first.enabled, 'V locator is muffled')
assert(units.empty?, 'Radar or locator paid for an occlusion query')
probe.close
puts 'PASS obstruction: one wall leaves 75% of the volume, thicker walls muffle more, low-pass unchanged, restored on a clear line, radar untouched'

program = SpatialProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = door_map
audio.load
door_state = GameRoomDeathmatch::Doors.new(door_map).state
audio.update(snapshot([[1, 'shot', 1, 9.0, 4.0, nil]], doors: door_state), viewer: 0, paused: false)
through_door = last_voice(program, 'deathmatch_shot')
closed_volume = through_door.volume
assert(closed_volume < clear_volume && through_door.effects.first.enabled, 'Closed door does not dampen the shot')
door_ratio = closed_volume / clear_volume
assert((door_ratio - Math.sqrt(0.75)).abs < 1e-9 && door_ratio > wall_ratio, "A closed door does not muffle half as much as a wall: #{door_ratio}")
assert((Math.log(door_ratio) / Math.log(wall_ratio) - 0.5).abs < 1e-9, 'A closed door is not half of a wall in decibels')
assert((through_door.effects.first.center - 2800.0 / 1.5).abs < 1e-9, "A closed door changed the low-pass cutoff: #{through_door.effects.first.center}")
open_doors = GameRoomDeathmatch::Doors.new(door_map)
open_doors.enter(6.0, 4.0)
audio.update(snapshot([[2, 'shot', 1, 9.0, 4.0, nil]], doors: open_doors.state), viewer: 0, paused: false)
assert(through_door.volume > closed_volume && !through_door.effects.first.enabled, 'Opening the door does not restore the shot')
audio.close
puts 'PASS doors: a closed door muffles half as much as a wall and an open door restores it'

program = SpatialProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = open_map
audio.load
audio.update(snapshot([[1, 'shot', 1, 9.0, 4.0, nil]]), viewer: 0, paused: false)
first = last_voice(program, 'deathmatch_shot')
first.finished = true
audio.tick
assert(first.closed && program.released.include?(first), 'Finished HRTF one-shot voices are not released')
assert(audio.toggle_hrtf == :off && program.saved == [false], 'Toggling HRTF off is not saved')
assert(program.sounds.select { |_, _, sound| !sound.closed }.all? { |_, _, sound| sound.is_a?(PlainSoundProbe) }, 'HRTF voices survive switching 3D sound off')
audio.update(snapshot([[2, 'shot', 1, 9.0, 4.0, nil]]), viewer: 0, paused: false)
plain = last_voice(program, 'deathmatch_shot')
assert(plain.is_a?(PlainSoundProbe) && plain.pan > 0.99 && plain.effects.first, 'Stereo fallback loses panning or obstruction filtering')
assert(audio.toggle_hrtf == :on && program.saved == [false, true], 'Toggling HRTF on is not saved')
audio.update(snapshot([[3, 'shot', 1, 9.0, 4.0, nil]]), viewer: 0, paused: false)
assert(last_voice(program, 'deathmatch_shot').is_a?(SpatialSoundProbe), 'HRTF does not return after toggling on')
audio.close
assert(program.sounds.all? { |_, _, sound| sound.closed }, 'Audio close leaks voices')
program = SpatialProgramProbe.new
program.hrtf_setting = false
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
audio.map = open_map
audio.update(snapshot([]), viewer: 0, paused: false)
assert(!audio.hrtf? && last_voice(program, 'deathmatch_radar').is_a?(PlainSoundProbe), 'Saved 3D-off setting is ignored')
audio.close
stereo = {}
[[:open, open_map], [:wall, walled]].each do |name, map|
  program = SpatialProgramProbe.new
  program.hrtf_setting = false
  audio = GameRoomDeathmatch::Audio.new(program)
  audio.map = map
  audio.load
  audio.update(snapshot([[1, 'shot', 1, 9.0, 4.0, nil]]), viewer: 0, paused: false)
  stereo[name] = last_voice(program, 'deathmatch_shot')
  audio.close
end
assert(stereo.values.all? { |voice| voice.is_a?(PlainSoundProbe) }, 'Stereo occlusion probe used HRTF voices')
program = SpatialProgramProbe.new
program.hrtf_setting = false
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = open_map
audio.load
audio.update(snapshot([[1, 'shot', 1, 9.0, 4.0, nil]], other: [4.0, 8.0]), viewer: 0, paused: false)
front_shot = last_voice(program, 'deathmatch_shot').frequency
audio.update(snapshot([[2, 'shot', 1, 4.0, 1.0, nil]], other: [4.0, 1.0]), viewer: 0, paused: false)
rear_shot = last_voice(program, 'deathmatch_shot').frequency
assert(front_shot == 48_000 && (rear_shot - 48_000 * 0.85).abs < 1e-6, "Stereo shot from behind is not lower: #{front_shot} -> #{rear_shot}")
audio.close
assert((stereo[:wall].volume / stereo[:open].volume - 0.75).abs < 1e-9, 'One wall does not leave 75% of the volume with 3D sound off')
assert(stereo[:wall].effects.first.enabled && (stereo[:wall].effects.first.center - 1400.0).abs < 1e-9, 'One wall changed the stereo low-pass cutoff')
Audio3DEffect.ready = false
program = SpatialProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
assert(!audio.hrtf? && audio.toggle_hrtf == :unavailable && program.saved.empty?, 'Missing Steam Audio is not reported as unavailable')
audio.close
Audio3DEffect.ready = true
program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
assert(!audio.hrtf? && audio.toggle_hrtf == :unavailable, 'Older hosts without spatial sounds do not fall back to stereo')
audio.close
puts 'PASS HRTF lifecycle: finished voices reaped, persisted toggle, rebuild, stereo fallback and older hosts'
