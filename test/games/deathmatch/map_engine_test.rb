require_relative '../../../lib/deathmatch/engine'

class DeathmatchTestMap
  def width; 60.0; end
  def height; 40.0; end
  def spawns; [[40.0, 4.0], [40.0, 36.0], [50.0, 4.0], [50.0, 36.0], [45.0, 4.0], [45.0, 36.0], [40.0, 20.0], [50.0, 20.0]]; end
  def walkable?(x, y, radius)
    x >= radius && y >= radius && x <= width - radius && y <= height - radius
  end
  def wall_distance(x, y, dx, dy)
    distances = []
    distances << (width - x) / dx if dx > 0
    distances << -x / dx if dx < 0
    distances << (height - y) / dy if dy > 0
    distances << -y / dy if dy < 0
    distances.min
  end
end

def assert(value, message)
  raise message unless value
end

map = DeathmatchTestMap.new
engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
assert(engine.map.equal?(map), 'engine discarded the table map')
assert(engine.players.map { |p| [p.x, p.y] } == map.spawns.first(2), 'initial spawns came from the old arena')
player, victim = engine.players
player.shield_left = victim.shield_left = 0.0
engine.step(1.0, inputs: {0 => {forward: 1}})
assert(player.y > 9.9, 'movement beyond the old arena width was rejected')
assert(engine.line_clear?(40, 10, 40, 36), 'old arena boundary blocks the selected map')
victim.y = 28.0
assert(GameRoomDeathmatch::Engine.target_in_aim(engine.players, 0, map: map) == 1, 'radar uses old map dimensions')
engine.command(0, 'fire')
assert(victim.health < 100, 'shot outside old arena failed to reach target')
player.x, player.y, player.angle = 59.64, 10.0, 90.0
engine.step(0.1, inputs: {0 => {forward: 1}})
assert(engine.snapshot['fx'].any? { |fx| fx[1] == 'boundary' }, 'selected map edge is silent')
assert(engine.walkable?(player.x, player.y), 'selected map edge failed collision')
assert(!engine.walkable?(60.1, 10), 'selected map allows escape')
seat = engine.add_player
newcomer = engine.players[seat]
assert(map.spawns.include?([newcomer.x, newcomer.y]), 'late join used legacy spawns')
assert(engine.line_clear?(40, 10, 40, 39.9), 'clear ray was truncated at the legacy north edge')
assert(!engine.line_clear?(40, 10, 40, 40.1), 'ray escaped the selected map')
class DeathmatchCenteredTestMap < DeathmatchTestMap
  def bounds; [-0.5, -0.5, width - 0.5, height - 0.5]; end
  def walkable?(x, y, radius)
    x >= bounds[0] + radius && y >= bounds[1] + radius && x <= bounds[2] - radius && y <= bounds[3] - radius
  end
end
centered = DeathmatchCenteredTestMap.new
[[59.14, 10.0, 90.0], [10.0, 39.14, 0.0], [-0.14, 10.0, 270.0], [10.0, -0.14, 180.0]].each do |x, y, angle|
  engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: centered)
  player = engine.players.first
  player.x, player.y, player.angle = x, y, angle
  engine.step(0.1, inputs: {0 => {forward: 1}})
  assert(engine.snapshot['fx'].any? { |fx| fx[1] == 'boundary' }, "integer-centered map edge at #{angle} is mistaken for an interior obstacle")
end
puts 'PASS map-dependent spawn, movement, rays, radar, collision cues and late joining'
