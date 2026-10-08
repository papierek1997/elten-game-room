require_relative '../../../lib/deathmatch/engine'

def assert(value, message)
  raise message unless value
end

engine = GameRoomDeathmatch::Engine.new(player_count: 2)
engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4.0, 4.0, 90.0
engine.players[1].x, engine.players[1].y = 28.0, 4.0
rows = engine.snapshot['p']
assert(rows[0][12] == 0 && GameRoomDeathmatch::Weapons.fetch(0).range == 20.0, 'probe does not use MK-14 at its original 20 m range')
assert(GameRoomDeathmatch::Engine.target_on_radar(rows, 0) == 1, 'MK-14 radar misses a visible enemy at 24 m')
puts 'PASS fixed radar range: MK-14 detects an enemy at 24 m'

assert(GameRoomDeathmatch::Engine::RADAR_RANGE == 40.0, 'Shared front radar range is not fixed at 40 m')
open_map = Object.new
def open_map.wall_distance(*); 1000.0; end
GameRoomDeathmatch::Weapons::DATA.each do |weapon|
  rows[0][12] = weapon.id
  [0.0, 12.0, 24.0, 24.999, 25.0, 26.0, 39.999, 40.0, 40.001].each do |distance|
    rows[1][0] = 4.0 + distance
    expected = distance <= 40.0 ? 1 : nil
    [[nil, false], [[0, 1], false], [[0, 0], true]].each do |teams, allies|
      actual = GameRoomDeathmatch::Engine.target_on_radar(rows, 0, map: open_map, teams: teams, allies: allies)
      assert(actual == expected, "#{weapon.name}, #{distance} m, teams #{teams.inspect}, allies #{allies}: got #{actual.inspect}")
    end
  end
end
engine.players[1].x = 28.0
assert(GameRoomDeathmatch::Engine.target_on_radar(engine.players, 0) == 1, 'Legacy engine player rows lost 24 m radar')
assert(GameRoomDeathmatch::Engine.target_in_aim(engine.players, 0).nil?, 'Fixed radar range widened the MK-14 firing ray')
engine.players.each { |player| player.shield_left = 0.0 }
engine.command(0, 'fire')
assert(engine.players[1].health == 100 && engine.snapshot['fx'].last[5].nil?, 'MK-14 damages a radar-only target at 24 m')
rows[0][12], rows[1][0] = 15, 46.0
assert(GameRoomDeathmatch::Engine.target_on_radar(rows, 0, map: open_map).nil?, 'Sniper radar extended past 40 m')
assert(GameRoomDeathmatch::Engine.target_in_aim(rows, 0, map: open_map) == 1, 'Sniper can no longer aim beyond the new radar range')
puts 'PASS all weapons, enemy/friend/FFA range boundaries, legacy rows and independent shooting range'

rows[0][0, 3] = [8.0, 8.0, 90.0]
rows[1][0, 2] = [12.0, 8.0]
assert(GameRoomDeathmatch::Engine.target_on_radar(rows, 0).nil?, 'Fixed radar range sees through a pillar')
rows[0][0, 3] = [4.0, 4.0, 0.0]
[-40.0, 40.0, -40.1, 40.1].each do |degrees|
  angle = degrees * Math::PI / 180.0
  rows[1][0, 2] = [4.0 + Math.sin(angle) * 3, 4.0 + Math.cos(angle) * 3]
  expected = degrees.abs <= 40 ? 1 : nil
  assert(GameRoomDeathmatch::Engine.target_on_radar(rows, 0) == expected, "Radar cone changed at #{degrees} degrees")
end
puts 'PASS radar cone remains inclusive at +/-40 degrees and pillars still block it'
