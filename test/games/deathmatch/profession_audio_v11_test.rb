require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/maps'

def assert(value, message)
  raise message unless value
end

def playback(snapshot, viewer, kind:, seat:, target: nil, distance: 0)
  program = RadarProgramProbe.new
  audio = GameRoomDeathmatch::Audio.new(program)
  audio.load
  snapshot = Marshal.load(Marshal.dump(snapshot))
  snapshot['p'][viewer][0], snapshot['p'][viewer][1], snapshot['p'][viewer][2] = 0, 0, 0 if viewer
  snapshot['p'][seat][0], snapshot['p'][seat][1] = distance, 0 unless seat == viewer
  snapshot['fx'] = [[1, kind, seat, distance, 0, target]]
  audio.update(snapshot, viewer: viewer, paused: false, radar_paused: true)
  [audio, program]
end

e = GameRoomDeathmatch::Engine.new(player_count: 4)
e.configure_professions(%w[soldier berserker partisan mercenary])
{'soldier' => [0, 30], 'berserker' => [1, 30], 'partisan' => [2, 21], 'mercenary' => [3, 40]}.each do |id, (seat, range)|
  listener = (seat + 1) % 4
  [0, range - 1, range].each do |distance|
    audio, program = playback(e.snapshot, listener, kind: 'step', seat: seat, distance: distance)
    steps = program.sounds.select { |asset, _, _| asset.start_with?('deathmatch_step') }
    assert(steps.any? { |_, _, sound| sound.plays > 0 } == (distance < range), "#{id} step range #{distance}")
    assert(steps.first[2].volume == 1.0, 'Close footstep loudness changed') if distance.zero?
    audio.close
  end
end
puts 'PASS per-source footstep fade-out 30/30/21/40 and unchanged near volume'

e.players[1].health = 49
program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
snapshot = e.snapshot.merge('fx' => [])
audio.update(snapshot, viewer: 0, paused: false)
asset = GameRoomDeathmatch::Professions::SOUNDS[:heartbeat_beat]
assert(program.sounds.none? { |id, _, _| id == asset }, 'Other listener heard heartbeat')
audio.update(snapshot, viewer: 1, paused: false)
heartbeat = program.sounds.find { |id, loop, _| id == asset && !loop }&.last
assert(heartbeat&.playing?, 'Own low-health heartbeat is missing')
audio.update(snapshot, viewer: 1, paused: false)
assert(heartbeat.plays == 1, 'Heartbeat restarts each snapshot')
snapshot['p'][1][3] = 50
audio.update(snapshot, viewer: 1, paused: false)
assert(!heartbeat.playing?, 'Heartbeat above threshold')
snapshot['p'][1][3] = 20
audio.update(snapshot, viewer: 1, paused: false)
assert(heartbeat.playing?, 'Heartbeat did not resume')
snapshot['p'][1][3] = 0
audio.update(snapshot, viewer: 1, paused: false)
assert(!heartbeat.playing?, 'Dead player heartbeat')
audio.close
assert(heartbeat.closed, 'Heartbeat voice leaked')
puts 'PASS heartbeat listener privacy, threshold, resume/death, deduplication and close'

4.times do |listener|
  audio, program = playback(e.snapshot, listener, kind: 'poison_tick', seat: 0, target: 2, distance: 5)
  sounds = program.sounds.select { |id, _, sound| id == GameRoomDeathmatch::Professions::SOUNDS[:poison_tick] && sound.plays > 0 }
  assert(!sounds.empty? == (listener == 2), 'Poison tracking sound leaked or was missing')
  assert(sounds.last[2].pan > 0, 'Poison tick is not positioned at victim') if listener == 2
  audio.close
end
puts 'PASS poison tick only reaches the poisoning Partisan at the victim position'

4.times do |listener|
  audio, program = playback(e.snapshot, listener, kind: 'poison_expired', seat: 0, target: 2, distance: 5)
  heard = program.sounds.any? { |id, _, sound| id == 'deathmatch_poison_expired' && sound.plays > 0 }
  assert(heard == [0, 2].include?(listener), 'Natural expiry privacy')
  audio.close
  audio, program = playback(e.snapshot, listener, kind: 'bow_ready', seat: 2)
  heard = program.sounds.any? { |id, _, sound| id == 'deathmatch_bow_ready' && sound.plays > 0 }
  assert(heard == (listener == 2), 'Bow ready privacy')
  audio.close
end
(13..16).each do |id|
  audio, program = playback(e.snapshot, 2, kind: "empty_#{id}", seat: 2)
  assert(program.sounds.any? { |asset, _, sound| asset == 'deathmatch_empty_click' && sound.plays > 0 }, 'New empty-click mapping')
  audio.close
end
audio, program = playback(e.snapshot, 0, kind: 'empty', seat: 0)
assert(program.sounds.any? { |asset, _, sound| asset == 'deathmatch_empty' && sound.plays > 0 }, 'Old empty cue changed')
audio.close
puts 'PASS expiry victim/source privacy, own bow readiness and new/old empty-click mapping'

['shot_13', 'poison_apply', 'poison_end', 'poison_cure'].each do |kind|
  audio, program = playback(e.snapshot, 0, kind: kind, seat: 2, target: 0)
  assert(program.sounds.none? { |_, _, sound| sound.plays > 0 }, "#{kind} leaked an effect")
  audio.close
end
['shot_16', 'shot_14', 'reload_14', 'shot_15', 'reload_15', 'charge', 'rage', 'dodge', 'entrench', 'hit', 'knife_hit', 'arrow_damage'].each do |kind|
  audio, program = playback(e.snapshot, 0, kind: kind, seat: 2, distance: 2)
  assert(program.sounds.any? { |_, _, sound| sound.plays > 0 }, "Temporary sound missing for #{kind}")
  audio.close
end
shot_levels = ['shot_14', 'shot_15'].map do |kind|
  audio, program = playback(e.snapshot, 0, kind: kind, seat: 2, distance: 90)
  sound = program.sounds.find { |_, _, voice| voice.plays > 0 }&.last
  assert(sound, 'Ordinary or sniper shot was cut off')
  level = sound.volume
  audio.close
  level
end
assert(shot_levels[1] > shot_levels[0], 'Sniper audible distance is not greater')
GameRoomDeathmatch::Professions::SOUNDS.each_value do |id|
  next unless id
  assert(File.file?(File.expand_path("../../../Audio/#{id}.opus", __dir__)), "Unpackaged temporary asset #{id}")
end
audio, program = playback(e.snapshot, 0, kind: 'arrow_damage', seat: 2, target: 0, distance: 2)
asset_id = GameRoomDeathmatch::CharacterVoices.asset('partisan', nil, 'arrow_damage', 1)
assert(program.sounds.any? { |asset, _, sound| asset == asset_id && sound.plays > 0 }, 'Arrow hit did not play the victim profession cry')
audio.close
puts 'PASS delivered assets, audible throw, arrow hit cry and long-distance sniper'

map = GameRoomDeathmatch::Maps.fetch('rtr_arena')
e = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
e.configure_professions(%w[soldier mercenary])
e.players.each { |p| p.x, p.y = 4, 4 }
item = e.presents.slots.first
item.x, item.y, item.kind, item.weapon_id, item.active = 4, 5, 2, 3, true
2.times do |viewer|
  program = RadarProgramProbe.new
  audio = GameRoomDeathmatch::Audio.new(program)
  audio.map = map
  audio.load
  audio.update(e.snapshot.merge('fx' => [[1, 'loot_spawn', 1, 4, 5, 0]]), viewer: viewer, paused: false)
  loot = program.sounds.select { |id, _, _| id.start_with?('rtr_present') }
  assert(loot.any? { |_, _, sound| sound.plays > 0 } == (viewer == 1), 'Foreign drop is audible to Soldier')
  audio.close
end
puts 'PASS foreign drops are absent from pickup loops/spawn cues for ineligible professions'
