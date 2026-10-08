require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/maps'
require_relative '../../../lib/deathmatch/doors'
require_relative '../../../lib/deathmatch/presents'
require_relative '../../support/deathmatch_audio'

def assert(value, message)
  raise message unless value
end

def world_map(doors: [], loot: 0, width: 100, height: 100, tiles: nil, ambient: [])
  GameRoomDeathmatch::Maps::Map.new(id: 'world_audio', name: 'World audio', width: width, height: height,
    tile_runs: tiles || [['1', width * height]], doors: doors, loot_header: loot.to_s,
    ambient: ambient, entities: [], warnings: [])
end

def world_snapshot(effects = [])
  {'p' => [[4.0, 4.0, 0.0, 100, 50, 0, 0, 0, 0, 0, 0, 0, 0, 2, 529],
           [7.0, 4.0, 0.0, 100, 50, 0, 0, 0, 0, 0, 0, 0, 0, 2, 529]], 'fx' => effects}
end

def voices(program, asset)
  program.sounds.select { |name, _, _| name == asset }.map(&:last)
end

def play_count(program, asset)
  voices(program, asset).sum(&:plays)
end

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
map = world_map(doors: [{x: 8, y: 4, label: 'adoor'}, {x: 1, y: 4, label: 'hdoor'},
  {x: 4, y: 1, label: '1'}])
audio.map = map
audio.load
assert(program.sounds.empty?, 'World effects are eagerly allocated before events')
state = world_snapshot([[1, 'door_open', 0, 8.0, 4.0, 0], [2, 'door_open', 0, 1.0, 4.0, 1],
  [3, 'door_close', 0, 4.0, 1.0, 2]])
audio.update(state, viewer: 0, paused: false)
east = voices(program, 'rtr_door_adoor_open').first
west = voices(program, 'rtr_door_hdoor_open').first
fallback = voices(program, 'rtr_door_default_close').first
assert(east && east.plays == 1 && east.pan > 0, 'Door opening does not select the map variant at the actual east door')
assert(west && west.plays == 1 && west.pan < 0, 'Different map doors share a variant or are centered on their actor')
assert(fallback && fallback.plays == 1 && fallback.frequency < 48_000, 'Missing label 1 does not fall back without losing rear positioning')
assert(map.doors.last[:label] == '1', 'Audio fallback rewrites the literal map label')
3.times { audio.update(state, viewer: 0, paused: false) }
assert([east, west, fallback].all? { |sound| sound.plays == 1 }, 'Repeated snapshot replays door events')
audio.close
assert(program.sounds.all? { |_, _, sound| sound.closed }, 'Door event handles leak on close')
puts 'PASS world audio: map-specific door events, literal fallback, object positions and deduplication'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
number = 0
(0..12).each do |id|
  %w[shot reload empty weapon_draw].each do |role|
    next if [4, 9].include?(id) && role != 'weapon_draw'
    kind = role == 'weapon_draw' || id.zero? ? role : "#{role}_#{id}"
    number += 1
    state = world_snapshot([[number, kind, 0, 4.0, 4.0, id]])
    audio.update(state, viewer: 0, paused: false)
    next if id == 4
    asset = id.zero? && role != 'weapon_draw' ? "deathmatch_#{role}" :
      "rtr_weapon_#{id}_#{role == 'shot' ? 'fire' : role.sub('weapon_', '')}"
    assert(play_count(program, asset) == 1, "Weapon #{id} #{role} did not use its verified recording")
    audio.update(state, viewer: 0, paused: false)
    assert(play_count(program, asset) == 1, "Weapon #{id} #{role} replays on a repeated snapshot")
  end
end
assert(program.sounds.none? { |asset, _, _| asset == 'rtr_weapon_4_draw' }, 'Fists invent a draw recording')
[4, 9].each do |id|
  3.times do
    number += 1
    audio.update(world_snapshot([[number, "swing_#{id}", 1, 8.0, 4.0, nil]]), viewer: 0, paused: false)
    variant = number % 3 + 1
    asset = "rtr_weapon_#{id}_fire#{variant == 1 ? '' : variant}"
    assert(play_count(program, asset) == 1, "Melee #{id} does not select all three wind-up variants")
  end
  count = program.sounds.sum { |_, _, sound| sound.plays }
  number += 1
  audio.update(world_snapshot([[number, "shot_#{id}", 1, 8.0, 4.0, nil]]), viewer: 0, paused: false)
  assert(program.sounds.sum { |_, _, sound| sound.plays } == count, 'Melee plays a second swing at impact')
end
audio.close
puts 'PASS world audio: all weapon fire/reload/empty/draw banks, wind-up variants only and event deduplication'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = world_map(doors: 80.times.map { |i| {x: i + 5, y: 4, label: 'adoor'} })
audio.load
state = world_snapshot([[1, 'health_take', 0, 8.0, 4.0, nil], [2, 'weapon_take', 0, 1.0, 4.0, 3],
  [3, 'ammo_take', 0, 7.0, 4.0, 3], [4, 'loot_spawn', 0, 4.0, 8.0, 0]])
audio.update(state, viewer: 0, paused: false, radar_paused: true)
assert(play_count(program, 'rtr_present_health_take') == 1, 'Health pickup is silent')
assert(play_count(program, 'rtr_present_weapon_take') == 2, 'Weapon and duplicate ammo do not use the same original take bank')
assert(play_count(program, 'rtr_present_spawn') == 1, 'Present creation is silent')
assert(voices(program, 'rtr_present_health_take').first.pan > 0, 'Own pickup is centered instead of placed on the object')
assert(voices(program, 'rtr_present_weapon_take').map(&:pan).min < 0, 'Simultaneous pickups share a positioned handle')
number = 4
2.times do
  8.times do |seat|
    (0..12).each do |id|
      %w[shot reload empty weapon_draw].each do |role|
        next if [4, 9].include?(id) && role != 'weapon_draw'
        number += 1
        kind = role == 'weapon_draw' || id.zero? ? role : "#{role}_#{id}"
        audio.update(world_snapshot([[number, kind, seat, 7.0, 4.0, id]]), viewer: 0, paused: false, radar_paused: true)
        assert(program.sounds.count { |asset, _, sound| !sound.closed && (asset.start_with?('rtr_weapon_') || %w[deathmatch_shot deathmatch_reload deathmatch_empty].include?(asset)) } <= 32,
          'Weapon switching accumulates every weapon bank for every seat')
      end
    end
  end
end
80.times do |door|
  number += 1
  audio.update(world_snapshot([[number, 'door_open', 0, door + 5.0, 4.0, door]]), viewer: 0, paused: false, radar_paused: true)
  assert(program.sounds.count { |asset, _, sound| !sound.closed && asset.start_with?('rtr_door_', 'rtr_present_') } <= 16,
    'World one-shots retain a handle for every door, item and actor')
end
count = program.sounds.sum { |_, _, sound| sound.plays }
audio.update(world_snapshot([[number + 1, 'door_close', 0, 5.0, 4.0, 0]]), viewer: 0, paused: true)
audio.update(world_snapshot([[number + 1, 'door_close', 0, 5.0, 4.0, 0]]), viewer: 0, paused: false, radar_paused: true)
assert(program.sounds.sum { |_, _, sound| sound.plays } == count, 'Resuming replays world events suppressed during pause')
audio.close
audio.close
assert(program.managed.sort_by(&:object_id) == program.released.sort_by(&:object_id), 'Bounded effects leak or double-release retired handles')
puts 'PASS world audio: present take/spawn, overlapping spatial voices, bounded weapon/world effects and paused deduplication'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
door_map = world_map(doors: 90.times.map { |i| {x: i + 5, y: 4, label: i.even? ? 'adoor' : 'hdoor'} },
  ambient: 12.times.map { |i| {asset: 'deathmatch_ambient_airloop', x: i + 5, y: 4} })
audio.map = door_map
audio.load
state = world_snapshot
state['d'] = GameRoomDeathmatch::Doors.new(door_map).state
audio.update(state, viewer: 0, paused: false)
loops = program.sounds.select { |asset, _, _| asset.start_with?('rtr_door_') }
assert(loops.length == 12 && loops.all? { |_, looped, sound| looped && sound.playing? }, 'Closed doors lack their independent nearest-twelve creak loops')
assert(program.sounds.count { |asset, _, sound| asset.start_with?('deathmatch_ambient_') && sound.playing? } == 8,
  'Door creaks take away the separate ambient voice budget')
assert(loops.map(&:first).uniq.sort == %w[rtr_door_adoor_loop rtr_door_hdoor_loop], 'Door creak variants ignore map labels')
doors = GameRoomDeathmatch::Doors.new(door_map)
doors.enter(5, 4)
state['d'] = doors.state
20.times { audio.update(state, viewer: 0, paused: false); audio.tick }
assert(loops.all? { |_, _, sound| sound.plays == 1 && sound.seeks == 1 }, 'Opening or updating a door restarts its creak loop')
sound = loops.first.last
volume = sound.volume
program.gain = 0.5
audio.tick
assert((sound.volume - volume * 0.5).abs < 1e-9, 'Door loops ignore current gain')
program.enabled = false
audio.tick
assert(loops.none? { |_, _, handle| handle.playing? }, 'Muted door creaks keep playing')
program.enabled = true
audio.tick
state['p'][0][0] = 85.0
audio.update(state, viewer: 0, paused: false)
assert(loops.all? { |_, _, handle| handle.closed }, 'Moving away retains old door decoders')
assert(program.sounds.count { |asset, _, handle| asset.start_with?('rtr_door_') && !handle.closed } == 12, 'Door loop pool grows while travelling')
state['p'][0][0] = 200.0
audio.update(state, viewer: 0, paused: false)
assert(program.sounds.none? { |asset, _, handle| asset.start_with?('rtr_door_') && !handle.closed }, 'Door loops retain sources beyond 40 units')
audio.close
assert(program.managed.sort_by(&:object_id) == program.released.sort_by(&:object_id), 'Door loop ownership leaks')
puts 'PASS world audio: independently bounded spatial door creaks, stable open/closed playback, live gain and distance culling'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = world_map(doors: [{x: 5, y: 4, label: 'adoor'}, {x: 4, y: 14, label: 'hdoor'}, {x: 22, y: 28, label: 'rdoor'}])
audio.load
state = world_snapshot
state['d'] = GameRoomDeathmatch::Doors.new(audio.instance_variable_get(:@map)).state
audio.update(state, viewer: 0, paused: false)
levels = %w[adoor hdoor rdoor].map { |label| voices(program, "rtr_door_#{label}_loop").first.volume }
expected = [1.0, 10.0, 30.0].map { |d| GameRoomDeathmatch::WorldAudio::DOOR_GAIN / (1.0 + d * GameRoomDeathmatch::WorldAudio::DOOR_ROLLOFF) }
assert(levels.zip(expected).all? { |a, b| (a - b).abs < 1e-9 }, "Door rolloff changed: #{levels.inspect}")
assert(20 * Math.log10(levels[0] / levels[1]) > 9.0, 'Door loudness barely changes between 1 and 10 cells')
audio.close
tiles = Array.new(100 * 100, '1')
(0...100).each { |y| tiles[y * 100 + 20] = '2' }
runs = tiles.chunk_while { |a, b| a == b }.map { |group| [group.first, group.length] }
walled = world_map(tiles: runs, doors: (0...14).map { |i| {x: 22 + i, y: 4, label: 'adoor'} } + [{x: 4, y: 30, label: 'hdoor'}])
program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = walled
audio.load
state = world_snapshot
state['d'] = GameRoomDeathmatch::Doors.new(walled).state
audio.update(state, viewer: 0, paused: false)
chosen = audio.instance_variable_get(:@door_sounds).keys
assert(chosen.include?(14) && chosen.length == 12, "A same-room door lost its voice to nearer doors behind a wall: #{chosen.sort.inspect}")
audio.close
puts 'PASS door rolloff is steep and same-room doors are voiced before nearer doors behind walls'

now = 0.0
program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program, clock: -> { now })
map = world_map(loot: 128)
presents = GameRoomDeathmatch::Presents.new(map)
presents.slots.each_with_index do |item, index|
  item.x, item.y, item.kind, item.weapon_id, item.active = index.zero? ? 5 : index % 89 + 6, 4, index.even? ? 1 : 2, 3, true
end
audio.map = map
audio.load
state = world_snapshot
state['l'] = presents.state
audio.update(state, viewer: 0, paused: false)
locators = -> { program.sounds.select { |asset, _, sound| %w[rtr_present_health_loop rtr_present_weapon_loop].include?(asset) && !sound.closed } }
assert(locators.call.length == 8, 'The 128-slot state does not select eight nearest active pickup voices')
assert(locators.call.all? { |_, looped, sound| !looped && sound.plays.zero? }, 'Pickup locators are continuous loops or play before 21 updates')
now = 0.335
audio.update(state, viewer: 0, paused: false)
assert(locators.call.all? { |_, _, sound| sound.plays.zero? }, 'Locator fires early')
now = 0.336
audio.tick
first = locators.call.map(&:last)
assert(first.all? { |sound| sound.plays == 1 && sound.seeks == 1 }, 'Locators do not pulse after 21 assumed 16ms updates')
20.times { audio.update(state, viewer: 0, paused: false); audio.tick }
assert(first.all? { |sound| sound.plays == 1 }, 'Steady snapshots restart locators every frame')
volume = first.first.volume
program.gain = 0.5
audio.tick
assert((first.first.volume - volume * 0.5).abs < 1e-9, 'Playing locator ignores current gain')
now = 0.672
audio.tick
assert(first.all? { |sound| sound.plays == 2 }, 'Locators fail to repeat at the port pulse interval')
program.enabled = false
audio.tick
assert(first.none?(&:playing?), 'Muted pickup locators continue playing')
program.enabled = true
presents.slots.first.active = false
state['l'] = presents.state
audio.update(state, viewer: 0, paused: false)
assert(first.first.closed && !first.first.playing?, 'Deactivated pickup leaves a stale locator sounding')
assert(GameRoomDeathmatch::Presents.decode(state['l'], map).length == 128 && presents.slots.count(&:active) == 127, 'The voice budget truncates gameplay slots')
state['p'][0][0] = 85.0
audio.update(state, viewer: 0, paused: false)
assert(first.all?(&:closed), 'Travelling retains old pickup decoder handles')
assert(locators.call.length == 8, 'Travelling increases the pickup voice budget')
state['p'][0][0] = 200.0
audio.update(state, viewer: 0, paused: false)
assert(locators.call.empty?, 'Pickup voices are retained outside 40 units')
audio.close
puts 'PASS world audio: 128 active-state slots, eight nearby pickup voices, timed non-looping pulses, live gain and removal'

now = 0.0
program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program, clock: -> { now })
map = world_map(loot: 1, doors: [{x: 8, y: 4, label: 'adoor'}])
presents = GameRoomDeathmatch::Presents.new(map)
item = presents.slots.first
item.x, item.y, item.kind, item.active = 5, 4, 1, true
state = world_snapshot
state['l'] = presents.state
audio.map = map
audio.load
locator_sounds = -> { program.sounds.select { |asset, _, _| asset == 'rtr_present_health_loop' }.map(&:last) }
stops = {
  'pause' => -> { audio.update(state, viewer: 0, paused: true) },
  'pending score' => -> { audio.update(state, viewer: 0, paused: false, radar_paused: true) },
  'dead viewer' => -> { dead = Marshal.load(Marshal.dump(state)); dead['p'][0][3] = 0; audio.update(dead, viewer: 0, paused: false) },
  'observer' => -> { audio.update(state, viewer: nil, paused: false) },
  'missing snapshot' => -> { audio.update(nil, viewer: 0, paused: false) },
  'missing loot state' => -> { audio.update(world_snapshot, viewer: 0, paused: false) },
  'invalid loot state' => -> { audio.update(world_snapshot.merge('l' => '!!!!!'), viewer: 0, paused: false) },
  'silence' => -> { audio.silence },
  'reset' => -> { audio.reset },
  'map change' => -> { audio.map = world_map },
  'close' => -> { audio.close }
}
stops.each do |label, stop|
  audio.load
  audio.map = map
  audio.update(state, viewer: 0, paused: false)
  now += 0.336
  audio.tick
  assert(locator_sounds.call.any?(&:playing?), "#{label} did not begin with audible pickups")
  stop.call
  now += 10.0
  3.times { audio.tick }
  assert(locator_sounds.call.none?(&:playing?), "#{label} leaves or revives stale pickup locators")
  unless ['dead viewer', 'observer', 'missing loot state', 'invalid loot state'].include?(label)
    assert(voices(program, 'rtr_door_adoor_loop').none?(&:playing?), "#{label} leaves or revives stale door creaks")
  end
end
count = program.sounds.length
audio.update(state, viewer: 0, paused: false)
audio.tick
assert(program.sounds.length == count, 'Delayed snapshot after close resurrects pickups')
audio.load
audio.tick
assert(program.sounds.none? { |_, _, sound| sound.playing? }, 'Reload revives stale world audio before a new snapshot')
audio.close
assert(program.managed.sort_by(&:object_id) == program.released.sort_by(&:object_id), 'World lifecycle leaks or double-releases managed sounds')
puts 'PASS world audio: pickup pause/death/observer/missing-invalid-state/reset/map/close lifecycle and delayed updates'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
tiles = Array.new(50 * 50, '1')
tiles[4 * 50 + 6] = '-1'
map = world_map(width: 50, height: 50, tiles: tiles.chunk(&:itself).map { |tile, run| [tile, run.length] })
audio.map = map
audio.load
state = world_snapshot
state['p'][1][0, 2] = [4.0, 8.0]
state['d'] = '0'
audio.update(state, viewer: 0, paused: false)
radar = voices(program, 'deathmatch_radar').first
assert(radar.nil?, 'Radar allocates a voice through a closed implicit map door')
state['d'] = '1'
audio.update(state, viewer: 0, paused: false)
radar = voices(program, 'deathmatch_radar').last
assert(radar.playing?, 'Radar fails to use replicated open door state')
state.delete('d')
audio.update(state, viewer: 0, paused: false)
assert(!radar.playing?, 'Missing door state keeps stale open radar geometry')
state['d'] = '1'
audio.update(state, viewer: 0, paused: false)
radar = voices(program, 'deathmatch_radar').last
state['d'] = 'z'
audio.update(state, viewer: 0, paused: false)
assert(!radar.playing?, 'Invalid door state keeps stale open radar geometry')
state['d'] = '1'
[0, 1, 4].each do |weapon|
  state['p'][0][12] = weapon
  state['p'][1][1] = 28.0
  audio.update(state, viewer: 0, paused: false)
  radar = voices(program, 'deathmatch_radar').last
  assert(GameRoomDeathmatch::Engine.target_on_radar(state['p'], 0, map: map) == 1, "Weapon #{weapon} radar misses 24 m target")
  assert(radar.playing? && (radar.volume - 0.55).abs < 1e-9, "Weapon #{weapon} radar is not audible at 24 m")
  state['p'][1][1] = 44.0
  audio.update(state, viewer: 0, paused: false)
  assert(radar.playing? && (radar.volume - 0.25).abs < 1e-9, "Weapon #{weapon} radar is not audible at 40 m")
  state['p'][1][1] = 44.001
  audio.update(state, viewer: 0, paused: false)
  assert(GameRoomDeathmatch::Engine.target_on_radar(state['p'], 0, map: map).nil?, "Weapon #{weapon} radar exceeds fixed range")
  assert(!radar.playing?, "Weapon #{weapon} radar still sounds beyond 40 m")
end
audio.close
puts 'PASS world audio: replicated implicit door radar geometry, stale/invalid flags and weapon-independent 40 m range'

new_assets = %w[default adoor hdoor jbdoor1 rdoor sdoor].flat_map do |label|
  %w[open close loop].map { |role| "rtr_door_#{label}_#{role}" }
end + %w[rtr_present_health_loop rtr_present_health_take rtr_present_weapon_loop rtr_present_weapon_take rtr_present_spawn]
(0..12).each do |id|
  if [4, 9].include?(id)
    new_assets.concat(['', '2', '3'].map { |suffix| "rtr_weapon_#{id}_fire#{suffix}" })
  else
    new_assets.concat(%w[fire reload empty].map do |role|
      id.zero? ? "deathmatch_#{role == 'fire' ? 'shot' : role}" : "rtr_weapon_#{id}_#{role}"
    end)
  end
  new_assets << "rtr_weapon_#{id}_draw" unless id == 4
end
assert(new_assets.length == 74, 'The verified RTR v1 audio mapping lost or invented assets')
assert(GameRoomDeathmatch::Audio::ASSETS.uniq == GameRoomDeathmatch::Audio::ASSETS, 'Audio registry contains duplicate names')
new_assets.each do |asset|
  assert(GameRoomDeathmatch::Audio::ASSETS.include?(asset), "Verified RTR audio is not registered: #{asset}")
  path = File.expand_path("../../../Audio/#{asset}.opus", __dir__)
  bytes = defined?(BinaryRulesLoad) ? BinaryRulesLoad.read(path) : File.binread(path)
  header = bytes.byteslice(0, 128)
  head = header.index('OpusHead')
  assert(header.start_with?('OggS') && head, "#{asset} is not Ogg Opus in the actual runtime input")
  assert(header.getbyte(head + 9) == 1, "#{asset} is not positional mono")
  assert(header.byteslice(head + 12, 4).unpack1('V') == 48_000, "#{asset} is not authored at 48 kHz")
  assert(bytes.bytesize > 128, "#{asset} contains only a header")
end
puts "PASS world audio: #{new_assets.length} verified bank names registered and read as mono 48kHz Opus (package-aware)"

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = world_map(doors: [{x: 8, y: 4, label: 'sdoor'}])
audio.load
state = world_snapshot([[1, 'shot_7', 1, 8.0, 4.0, nil], [2, 'door_open', 0, 8.0, 4.0, 0],
  [3, 'weapon_draw', 0, 8.0, 4.0, 9]])
audio.update(state, viewer: 0, paused: false)
shot = voices(program, 'rtr_weapon_7_fire').first
door = voices(program, 'rtr_door_sdoor_open').first
draw = voices(program, 'rtr_weapon_9_draw').first
assert(shot.pan > 0 && door.pan > 0 && draw.pan.zero?, 'Weapon actor and world object positioning were conflated')
levels = [shot.volume, door.volume, draw.volume]
program.gain = 0.25
audio.tick
[shot, door, draw].each_with_index do |sound, i|
  assert((sound.volume - levels[i] * 0.25).abs < 1e-9, 'A playing weapon or door event ignores current gain')
end
state['p'][0][2] = 180.0
audio.update(state, viewer: 0, paused: false)
assert(shot.pan < 0 && door.pan < 0 && draw.pan.zero?, 'Turning fails to rotate already-playing world/remote weapon effects')
audio.map = world_map
assert(door.closed && !door.playing?, 'Map change retains an old door one-shot')
audio.close
puts 'PASS world audio: current gain and listener rotation apply to active weapon/draw/world events; map change retires world shots'
