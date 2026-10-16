require_relative '../../../lib/deathmatch/audio'
require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/maps'

def assert(value, message)
  raise message unless value
end

class AwarenessMapProbe
  attr_accessor :blocked_rear
  def wall_distance(_x, _y, _dx, dy)
    @blocked_rear && dy < 0 ? 1.0 : 1000.0
  end
end

class Audio3DEffect
  def self.load; true; end
end

class AwarenessSpatialSound < RadarSoundProbe
  attr_accessor :spatial_position
  def spatial?; true; end
  def stop; pause; end
end

class AwarenessSpatialProgram < RadarProgramProbe
  def create_spatial_sound_from_asset(asset, position:, loop:)
    sound = AwarenessSpatialSound.new
    sound.spatial_position = position
    @sounds << [asset, loop, sound]
    sound
  end
end

def awareness_fixture(count: 4, assist: false, spatial: false)
  clock = Struct.new(:now).new(0.0)
  program = (spatial ? AwarenessSpatialProgram : RadarProgramProbe).new
  program.define_singleton_method(:deathmatch_preferences) { {'aim_assist' => assist} }
  audio = GameRoomDeathmatch::Audio.new(program, clock: -> { clock.now })
  map = AwarenessMapProbe.new
  audio.map = map
  audio.load
  state = GameRoomDeathmatch::Engine.new(player_count: count).snapshot.merge('fx' => [])
  state['p'].each { |row| row[0, 3] = [50.0, 50.0, 0.0]; row[10] = 0.0 }
  [audio, program, state, clock, map]
end

def place_target(state, seat, bearing, distance)
  angle = bearing * Math::PI / 180.0
  state['p'][seat][0, 2] = [50.0 + Math.sin(angle) * distance, 50.0 + Math.cos(angle) * distance]
end

def active_radar(program)
  program.sounds.select { |asset, _, sound| asset.match?(/deathmatch_(radar|locate|target_lock)/) && sound.playing? }
end

failures = []
cases = {
  'front side 35 m, rear 8 m and front near each have their own positioned voice' => lambda do
    audio, program, state, _clock, = awareness_fixture
    begin
      place_target(state, 1, -10, 8)
      place_target(state, 2, 70, 35)
      place_target(state, 3, 180, 8)
      audio.update(state, viewer: 0, paused: false)
      active = active_radar(program)
      assert(active.map(&:first).sort == %w[deathmatch_radar deathmatch_radar deathmatch_radar_back], 'Missing independent front/front/back voices')
      front = active.select { |asset, _, _| asset == 'deathmatch_radar' }.map(&:last)
      assert(front.map(&:pan).min < 0 && front.map(&:pan).max > 0.9, 'Front voices are not positioned at both opponents')
      assert(front.map(&:frequency).sort == [36_000, 48_000], 'Per-target weapon range pitch was lost')
      assert(active.find { |asset, _, _| asset.end_with?('_back') }.last.frequency == 48_000, 'Rear ping changed pitch')
    ensure
      audio.close
    end
  end,
  'rear 15 m is excluded and a rear wall stops only its own voice' => lambda do
    audio, program, state, clock, map = awareness_fixture
    begin
      place_target(state, 1, -10, 8)
      place_target(state, 2, 70, 35)
      place_target(state, 3, 180, 15)
      audio.update(state, viewer: 0, paused: false)
      assert(active_radar(program).size == 2, 'Rear 15 m inclusion or missing front side target')
      place_target(state, 3, 180, 8)
      audio.update(state, viewer: 0, paused: false)
      rear = active_radar(program).find { |asset, _, _| asset.end_with?('_back') }&.last
      assert(rear, 'Rear 8 m has no muffled voice')
      front = active_radar(program).reject { |asset, _, _| asset.end_with?('_back') }.map(&:last)
      map.blocked_rear = true
      clock.now = 0.304
      audio.update(state, viewer: 0, paused: false)
      assert(!rear.playing? && active_radar(program).size == 2, 'Occluded rear voice remains active')
      assert(front.all? { |sound| sound.plays == 2 }, 'Occlusion reset another target timer')
    ensure
      audio.close
    end
  end,
  'lock removes only that seat and does not suppress other radar targets' => lambda do
    audio, program, state, _clock, = awareness_fixture(assist: true)
    begin
      place_target(state, 1, 0, 8)
      place_target(state, 2, 70, 35)
      place_target(state, 3, 180, 8)
      audio.update(state, viewer: 0, paused: false)
      assert(active_radar(program).map(&:first).sort == %w[deathmatch_radar deathmatch_radar_back deathmatch_target_lock], 'Lock duplicates its target or suppresses other seats')
      assert(GameRoomDeathmatch::AimAssist.target(state['p'], 0, map: audio.instance_variable_get(:@map)) == 1, 'Lock choice changed')
    ensure
      audio.close
    end
  end,
  'all-target API preserves the separate nearest-cone query' => lambda do
    audio, _program, state, _clock, map = awareness_fixture
    begin
      place_target(state, 1, 20, 20)
      place_target(state, 2, 70, 5)
      place_target(state, 3, 180, 8)
      assert(GameRoomDeathmatch::Engine.radar_targets(state['p'], 0, map: map) == {1 => :front, 2 => :front, 3 => :back}, 'Wrong target zones')
      assert(GameRoomDeathmatch::Engine.target_on_radar(state['p'], 0, map: map) == 1, 'Closer side target displaced cone query')
    ensure
      audio.close
    end
  end
}
cases['front/rear boundaries, health, jump, both team filters and immutable rows'] = lambda do
  audio, _program, state, _clock, map = awareness_fixture(count: 2)
  begin
    [-180, -90.001, -90, -40, 0, 40, 90, 90.001, 180].each do |bearing|
      front = bearing.abs <= 90
      [0, 9.999, 10, 10.001, 39.999, 40, 40.001].each do |distance|
        place_target(state, 1, bearing, distance)
        expected = distance <= (front ? 40 : 10) ? {1 => (front || distance.zero? ? :front : :back)} : {}
        [[nil, false], [[0, 1], false], [[0, 0], true]].each do |teams, allies|
          before = Marshal.dump(state)
          targets = GameRoomDeathmatch::Engine.radar_targets(state['p'], 0, map: map, teams: teams, allies: allies)
          assert(targets == expected, "Wrong zone/range at #{bearing} degrees, #{distance} m: #{targets}")
          assert(Marshal.dump(state) == before, 'Radar query mutated the simulation snapshot')
        end
      end
    end
    place_target(state, 1, 180, 8)
    [[0, 3, 0], [1, 3, 0]].each do |seat, index, value|
      saved = state['p'][seat][index]
      state['p'][seat][index] = value
      assert(GameRoomDeathmatch::Engine.radar_targets(state['p'], 0, map: map).empty?, 'Dead player is audible')
      state['p'][seat][index] = saved
    end
    state['p'][0][10] = 0.2
    assert(GameRoomDeathmatch::Engine.radar_targets(state['p'], 0, map: map) == {1 => :back}, 'Own jump silenced the radar')
    state['p'][0][10] = 0.0
    [nil, -1, 2].each do |seat|
      assert(GameRoomDeathmatch::Engine.radar_targets(state['p'], seat, map: map).empty?, 'Invalid observer seat receives targets')
    end
    assert(GameRoomDeathmatch::Engine.radar_targets(state['p'], 0, map: map, teams: [0, 0]).empty?, 'Enemy set includes teammate')
    assert(GameRoomDeathmatch::Engine.radar_targets(state['p'], 0, map: map, teams: [0, 1], allies: true).empty?, 'Friend set includes enemy')
  ensure
    audio.close
  end
end

cases['jump keeps ordinary radar but removes exact lock until landing'] = lambda do
  audio, program, state, clock, map = awareness_fixture(count: 2, assist: true)
  begin
    place_target(state, 1, 0, 8)
    audio.update(state, viewer: 0, paused: false)
    assert(active_radar(program).map(&:first) == ['deathmatch_target_lock'], 'Missing ground lock')
    state['p'][1][10] = 0.6
    clock.now = 0.1
    audio.update(state, viewer: 0, paused: false)
    assert(GameRoomDeathmatch::AimAssist.target(state['p'], 0, map: map).nil?, 'Jump became hittable for aim assistance')
    assert(active_radar(program).map(&:first) == ['deathmatch_radar'], 'Jump disappeared instead of falling back to ordinary radar')
    state['p'][1][10] = 0.0
    clock.now = 0.8
    audio.update(state, viewer: 0, paused: false)
    assert(active_radar(program).map(&:first) == ['deathmatch_target_lock'], 'Landing failed to restore exact lock')
  ensure
    audio.close
  end
end

cases['independent pulse cadence, deferred front/back asset changes and no backlog'] = lambda do
  audio, program, state, clock, = awareness_fixture
  begin
    place_target(state, 1, 0, 8)
    place_target(state, 2, 70, 35)
    place_target(state, 3, 180, 8)
    audio.update(state, viewer: 0, paused: false)
    near, far, rear = active_radar(program).map(&:last)
    clock.now = 0.12
    audio.tick
    assert([near, far, rear].map(&:plays) == [2, 1, 1], 'Independent front pulse timers were lost')
    place_target(state, 1, -170, 8)
    clock.now = 0.121
    audio.update(state, viewer: 0, paused: false)
    assert(!near.closed && near.plays == 2 && program.sounds.size == 3, 'Crossing restarts or allocates before the next pulse')
    clock.now = 0.424
    audio.tick
    assert(near.closed && far.plays == 2 && rear.plays == 2, 'Crossing reset other timers or kept the old asset')
    replacement = active_radar(program).map(&:last) - [far, rear]
    assert(replacement.size == 1 && replacement.first.plays == 1 && replacement.first.frequency == 48_000, 'Back replacement is missing or pitched')
    place_target(state, 1, 0, 8)
    clock.now = 0.425
    audio.update(state, viewer: 0, paused: false)
    assert(!replacement.first.closed, 'Back-to-front crossing restarted early')
    clock.now = 0.544
    audio.tick
    assert(replacement.first.closed, 'Back-to-front crossing did not replace its own asset')
    before = active_radar(program).to_h { |_asset, _looped, sound| [sound, sound.plays] }
    clock.now = 100
    audio.tick
    assert(before.all? { |sound, plays| sound.plays == plays + 1 }, 'Delayed UI replayed pulse backlog')
  ensure
    audio.close
  end
end

cases['eight-seat team radar stays bounded and cleans up across lifecycle and roster changes'] = lambda do
  audio, program, state, clock, = awareness_fixture(count: 8)
  begin
    audio.teams = [0, 0, 0, 0, 1, 1, 1, 1]
    (1..7).each { |seat| place_target(state, seat, seat.odd? ? 70 : 170, 8) }
    audio.update(state, viewer: 0, paused: false)
    assert(active_radar(program).map(&:first).tally == {'deathmatch_radar_friend' => 2, 'deathmatch_radar_friend_back' => 1,
      'deathmatch_locate' => 2, 'deathmatch_locate_back' => 2}, 'Team assets or per-seat front/back partition is wrong')
    audio.instance_variable_get(:@radar_voices).each do |(_kind, seat), (sound, _frequency, _asset)|
      distance = Math.hypot(state['p'][seat][0] - 50, state['p'][seat][1] - 50)
      assert(sound.volume == GameRoomDeathmatch::Audio.radar_level(distance), 'Rear radar applies extra attenuation instead of the shared curve')
    end
    [-> { audio.silence }, -> { audio.reset }, -> { audio.update(nil, viewer: 0, paused: false) },
      -> { audio.update(state, viewer: nil, paused: false) }, -> { audio.update(state, viewer: 0, paused: true) },
      -> { audio.update(state, viewer: 0, paused: false, radar_paused: true) }].each do |stop|
      audio.update(state, viewer: 0, paused: false)
      assert(active_radar(program).size == 7, 'Lifecycle probe did not reacquire seven seats')
      stop.call
      clock.now += 1
      audio.tick
      assert(active_radar(program).empty?, 'Lifecycle stop revived stale radar')
    end
    12.times do |index|
      audio.teams = index.even? ? [0, 1, 1, 1, 0, 0, 0, 0] : nil
      audio.update(state, viewer: index % 2, paused: false)
      assert(program.sounds.count { |_, _, sound| !sound.closed } <= 8, 'Roster or team changes leaked live handles')
    end
    state['p'].slice!(2, 6)
    audio.update(state, viewer: 0, paused: false)
    assert(active_radar(program).size == 1, 'Removed seats retain radar voices')
  ensure
    audio.close
  end
  assert(program.managed.sort_by(&:object_id) == program.released.sort_by(&:object_id), 'Radar close leaks or double-releases voices')
  audio.load
  audio.tick
  assert(active_radar(program).empty?, 'Reload revived the preceding match')
  audio.close
end

cases['3D positions follow every source and turning centers that target without changing rear pitch'] = lambda do
  audio, program, state, clock, = awareness_fixture(spatial: true)
  begin
    place_target(state, 1, -10, 8)
    place_target(state, 2, 70, 35)
    place_target(state, 3, 180, 8)
    audio.update(state, viewer: 0, paused: false)
    near, far, rear = active_radar(program).map(&:last)
    assert(near.spatial_position[0] < 0 && far.spatial_position[0] > 0.9 && rear.spatial_position[2] > 0.99, '3D radar lost individual source directions')
    assert(rear.frequency == 48_000, 'Spatial back cue changes pitch')
    state['p'][0][2] = 70
    clock.now = 0.06
    audio.update(state, viewer: 0, paused: false)
    assert(far.spatial_position[0].abs < 1e-9 && far.spatial_position[2] < -0.99, 'Turning toward the side target did not center it')
    assert(far.plays == 1, 'Turning restarts the far voice on each update')
  ensure
    audio.close
  end
end

cases['lock beyond 40 m retains its original range, gain and cadence without suppressing radar'] = lambda do
  audio, program, state, clock, = awareness_fixture(assist: true)
  begin
    state['p'][0][12] = 15
    place_target(state, 1, 0, 55)
    place_target(state, 2, 70, 35)
    place_target(state, 3, 180, 8)
    audio.update(state, viewer: 0, paused: false)
    lock = active_radar(program).find { |asset, _, _| asset == 'deathmatch_target_lock' }.last
    assert(active_radar(program).size == 3, 'Long-range lock suppresses other targets')
    assert(lock.frequency == 48_000 && (lock.volume - 1.0 / (1.0 + 55 * 0.12)).abs < 1e-9, 'Radar curve changed lock pitch or gain')
    clock.now = 0.149
    audio.tick
    assert(lock.plays == 1, 'Long-range lock is premature')
    clock.now = 0.15
    audio.tick
    assert(lock.plays == 2, 'Long-range lock cadence changed')
  ensure
    audio.close
  end
end

cases['real closed/open doors and map walls occlude both front and rear awareness'] = lambda do
  audio, program, state, _clock, = awareness_fixture(count: 2)
  begin
    map = GameRoomDeathmatch::Maps::Map.new({id: 'radar_doors', name: 'Radar doors', width: 20, height: 20,
      tile_runs: [['1', 400]], doors: [{x: 5, y: 10, label: 'default', category: 6}], ambient: [], entities: [], warnings: []})
    audio.map = map
    state['p'][0][0, 3] = [5.0, 14.0, 0.0]
    state['p'][1][0, 2] = [5.0, 6.0]
    state['d'] = '0'
    audio.update(state, viewer: 0, paused: false)
    assert(active_radar(program).empty?, 'Rear radar penetrates a closed real door')
    state['d'] = '1'
    audio.update(state, viewer: 0, paused: false)
    assert(active_radar(program).map(&:first) == ['deathmatch_radar_back'], 'Rear radar ignores open real door state')
    state['p'][0][2] = 180
    state['d'] = '0'
    audio.update(state, viewer: 0, paused: false)
    assert(active_radar(program).empty?, 'Front radar penetrates the same closed door')
    state['d'] = '1'
    audio.update(state, viewer: 0, paused: false)
    assert(active_radar(program).map(&:first) == ['deathmatch_radar'], 'Front radar ignores open real door state')
    audio.map = GameRoomDeathmatch::Maps.fetch('arena')
    state['p'][0][0, 3] = [8.0, 8.0, 270.0]
    state['p'][1][0, 2] = [12.0, 8.0]
    audio.update(state, viewer: 0, paused: false)
    assert(active_radar(program).empty?, 'Rear radar penetrates a real arena pillar')
  ensure
    audio.close
  end
end

cases.each do |name, test|
  begin
    test.call
    puts "PASS #{name}"
  rescue StandardError => error
    failures << "#{name}: #{error.class}: #{error.message}"
  end
end
abort failures.join("\n") unless failures.empty?
