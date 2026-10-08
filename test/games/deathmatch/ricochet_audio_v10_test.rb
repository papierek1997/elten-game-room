require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/maps'
require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch_audio'

class Audio3DEffect
  def self.load; true; end
end

class BiquadFilterEffect
  def self.available?; true; end
  attr_accessor :center, :enabled
  def initialize(filter:, center:, enabled:)
    @center, @enabled = center, enabled
  end
end

class RicochetSound < RadarSoundProbe
  attr_accessor :spatial_position
  attr_reader :effects
  def initialize(spatial)
    super()
    @spatial, @effects = spatial, []
  end
  def spatial?; @spatial; end
  def finished?; !!@closed; end
  def stop; pause; end
  def effect_add(effect); @effects << effect; end
end

class RicochetProgram < RadarProgramProbe
  attr_accessor :hrtf
  def create_sound_from_asset(asset, loop:)
    sound = RicochetSound.new(false)
    @sounds << [asset, loop, sound]
    sound
  end
  def create_spatial_sound_from_asset(asset, position:, loop:)
    sound = RicochetSound.new(true)
    sound.spatial_position = position
    @sounds << [asset, loop, sound]
    sound
  end
  private
  def deathmatch_hrtf?; @hrtf; end
end

module RicochetAudioTest
  def self.assert(value, message)
    raise message unless value
  end
  def self.voices(program)
    program.sounds.select { |asset, _, _| asset.start_with?('rtr_rico_') }.map(&:last)
  end
  def self.state(number, seat: 0, x: 8.0, y: 4.0, variant: 1)
    {'p' => [[4.0, 4.0, 0.0, 100], [6.0, 4.0, 180.0, 100]],
      'fx' => [[number, 'ricochet', seat, x, y, variant]]}
  end

  [false, true].product(['0', '-1'], [0, 1], [-1, 1], [false, true], [0.0, 15.0]).each do |hrtf, tile, axis, direction, wire, offset|
    tiles = Array.new(20 * 20, '1')
    20.times { |i| tiles[axis.zero? ? 8 * 20 + i : i * 20 + 8] = tile }
    map = GameRoomDeathmatch::Maps::Map.new(id: 'rico_boundary', name: 'Rico boundary', width: 20, height: 20,
      tile_runs: tiles.chunk(&:itself).map { |value, run| [value, run.length] },
      doors: [], loot_header: '0', ambient: [], entities: [], warnings: [])
    engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: map, seed: 47)
    shooter, listener = engine.players
    shooter.x, shooter.y = axis.zero? ? [8 - direction * 4.0, 10.0] : [10.0, 8 - direction * 4.0]
    listener.x, listener.y = axis.zero? ? [8 + direction * 4.0, 10.0] : [10.0, 8 + direction * 4.0]
    shooter.angle = axis.zero? ? (direction > 0 ? 90.0 : 270.0) : (direction > 0 ? 0.0 : 180.0)
    shooter.angle += offset
    listener.angle = (shooter.angle + 180.0) % 360
    engine.command(0, 'fire')
    snapshot = engine.snapshot
    if wire
      client = GameRoomDeathmatch::Client.allocate
      client.instance_variable_set(:@match, 'rico-occlusion')
      client.instance_variable_set(:@epoch, 'epoch')
      packet = client.send(:encode_packet, {'action' => 'snapshot', 'state' => snapshot}, kind: 'state', sequence: 1)
      snapshot = JSON.parse(packet).fetch('d').fetch('state')
    end
    impact = snapshot['fx'].find { |row| row[1] == 'ricochet' }
    label = [hrtf, tile, axis, direction, wire, offset].inspect
    assert(impact, "Missing boundary impact #{label}")
    program = RicochetProgram.new
    program.hrtf = hrtf
    audio = GameRoomDeathmatch::Audio.new(program)
    audio.map = map
    audio.load
    begin
      audio.update(snapshot, viewer: 1, paused: false)
      sound = voices(program).last
      units = audio.send(:occlusion_units, snapshot['p'][1], *impact[3, 2])
      assert(units > 0, "Boundary source bypasses #{tile == '0' ? 'wall' : 'door'} occlusion #{label}: #{impact.inspect}")
      assert(sound && sound.effects.first.enabled, "Boundary impact has no filter #{label}")
      blocked = sound.volume
      audio.map = GameRoomDeathmatch::Maps::Map.new(map.data.merge(tile_runs: [['1', 20 * 20]], doors: []))
      audio.reset
      audio.update(snapshot, viewer: 1, paused: false)
      assert(voices(program).last.volume > blocked, "Boundary impact is not attenuated #{label}")
    ensure
      audio.close
    end
  end
  puts 'PASS Engine cardinal/oblique impacts on both wall/door faces along both axes retain occlusion, gain and filter in local/wire stereo/HRTF audio'

  [false, true].each do |hrtf|
    program = RicochetProgram.new
    program.hrtf = hrtf
    audio = GameRoomDeathmatch::Audio.new(program)
    audio.load
    begin
      audio.update(state(1), viewer: 0, paused: false)
      own = voices(program).last
      assert(own && own.plays == 1 && own.spatial? == hrtf, 'Own ricochet is missing or bypasses spatial path')
      assert(hrtf ? own.spatial_position[0] > 0.99 : own.pan > 0.99, 'Own impact is centered on the shooter')
      level = own.volume
      audio.update(state(2, seat: 1, variant: 1), viewer: 0, paused: false)
      remote = voices(program).last
      assert(remote && !remote.equal?(own) && remote.volume == level, 'Remote and own world impacts use different gain or one shared voice')
      3.times { audio.update(state(2, seat: 1), viewer: 0, paused: false) }
      assert(voices(program).sum(&:plays) == 2, 'Repeated snapshot replays a ricochet')
      audio.update(state(3, x: 16.0), viewer: 0, paused: false)
      assert(voices(program).last.volume < level, 'Distance does not attenuate impact')
      turn = state(3, x: 16.0)
      turn['p'][0][2] = 180.0
      audio.update(turn, viewer: 0, paused: false)
      sound = voices(program).last
      assert(hrtf ? sound.spatial_position[0] < -0.99 : sound.pan < -0.99, 'Listener rotation does not move playing impact')
      program.gain = 0.25
      audio.tick
      assert(sound.volume < level * 0.25, 'Live game gain does not affect impact')
      program.enabled = false
      audio.tick
      assert(voices(program).all? { |voice| voice.volume.zero? }, 'Game mute leaves ricochets audible')
      program.enabled, program.gain = true, 1.0
      wall = Array.new(20 * 10, '1')
      10.times { |y| wall[6 * 10 + y] = '0' }
      audio.map = GameRoomDeathmatch::Maps::Map.new(id: 'rico_audio', name: 'Rico audio', width: 20, height: 10,
        tile_runs: wall.chunk(&:itself).map { |tile, run| [tile, run.length] },
        doors: [], ambient: [], entities: [], warnings: [])
      audio.update(state(4), viewer: 0, paused: false)
      blocked = voices(program).last
      assert(blocked.volume < level && blocked.effects.first.enabled, 'Wall occlusion/filter does not affect impact')
      100.times { |i| audio.update(state(i + 5, variant: i % 10 + 1), viewer: 0, paused: false) }
      assert(voices(program).count { |voice| !voice.closed } <= 16, 'Ricochet decoder pool is unbounded')
      count = voices(program).sum(&:plays)
      audio.update(state(105), viewer: 0, paused: true)
      audio.update(state(105), viewer: 0, paused: false)
      assert(voices(program).sum(&:plays) == count, 'Pause resume replays an old impact')
      audio.reset
      audio.update(state(1), viewer: 0, paused: false)
      assert(voices(program).sum(&:plays) == count + 1, 'New match fails to reset effect cursor')
    ensure
      audio.close
    end
    assert(program.managed.sort_by(&:object_id) == program.released.sort_by(&:object_id), 'Ricochet voices leak or are double released')
    puts "PASS ricochet #{hrtf ? 'HRTF' : 'stereo'}: own/remote, overlap, position, rotation, distance, occlusion, gain, mute, dedup, bounded pool and lifecycle"
  end
end
