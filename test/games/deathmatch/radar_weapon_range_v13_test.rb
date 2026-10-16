require_relative '../../../lib/deathmatch/audio'
require_relative '../../support/deathmatch_audio'

def assert(value, message)
  raise message unless value
end

def radar_frequency(weapon, distance)
  program = RadarProgramProbe.new
  audio = GameRoomDeathmatch::Audio.new(program)
  audio.load
  engine = GameRoomDeathmatch::Engine.new(player_count: 2)
  state = engine.snapshot
  state['p'][0][0], state['p'][0][1], state['p'][0][2], state['p'][0][12] = 4.0, 4.0, 70.0, weapon
  state['p'][1][0], state['p'][1][1] = 4.0 + distance, 4.0
  state['p'].each { |row| row[10] = 0.0 if row.length > 10 }
  audio.update(state, viewer: 0, paused: false)
  radar = program.sounds.find { |asset, _, _| asset == GameRoomDeathmatch::Audio::RADAR_ASSET }&.last
  lock = program.sounds.find { |asset, _, sound| asset == GameRoomDeathmatch::Audio::RADAR_ASSETS[:lock] && sound.plays > 0 }
  result = [radar&.plays.to_i, radar&.frequency, !lock.nil?]
  audio.close
  result
end

mk14 = GameRoomDeathmatch::Weapons.fetch(0)
assert(mk14.range == 20.0, 'Probe expects the MK-14 range of 20 m')
pitch = GameRoomDeathmatch::Audio::OUT_OF_RANGE_PITCH
assert(pitch < 1.0, 'Out-of-range radar must sound lower')
plays, far, = radar_frequency(0, 23.0)
assert(plays == 1 && (far - 48_000 * pitch).abs < 1e-6, "Radar beyond the weapon range is not lowered: #{far.inspect}")
plays, near, = radar_frequency(0, 18.0)
assert(plays == 1 && near == 48_000, "Radar within the weapon range changed pitch: #{near.inspect}")
plays, revolver, = radar_frequency(14, 23.0)
assert(plays == 1 && revolver == 48_000, 'Revolver range 25 should keep normal radar pitch at 23 m')
plays, sniper, = radar_frequency(15, 24.0)
assert(plays == 1 && sniper == 48_000, 'Sniper range 70 should keep normal radar pitch inside the radar range')
puts 'PASS radar ping drops in pitch only when the opponent is beyond the selected weapon range'

weapon = GameRoomDeathmatch::Weapons.fetch(15)
assert((weapon.fire_interval - 1.95).abs < 1e-9, "Sniper interval is not 1.95 s: #{weapon.fire_interval}")
assert(GameRoomDeathmatch::KeyboardTurn::BRAKE_TIME == 0.3, 'Keyboard aim brake is not the agreed 300 ms')
puts 'PASS sniper interval remains 1.95 s and the keyboard aim brake uses the agreed 300 ms'
