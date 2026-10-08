require_relative '../../../lib/deathmatch/maps'
require_relative '../../../lib/deathmatch/doors'
require_relative '../../support/assertions'

include GameRoomTest::Assertions

def reference_box(x, y, dx, dy, box, epsilon)
  near, far = 0.0, Float::INFINITY
  [[x, dx, box[0], box[2]], [y, dy, box[1], box[3]]].each do |origin, direction, low, high|
    if epsilon.zero? ? direction.zero? : direction.abs < epsilon
      far = -1.0 if origin < low || origin > high
    else
      first, last = [(low - origin) / direction, (high - origin) / direction].minmax
      near, far = [near, first].max, [far, last].min
    end
  end
  [near, far]
end

def reference_wall(map, x, y, dx, dy)
  return 0.0 unless [x, y, dx, dy].all? { |v| v.is_a?(Numeric) && v.finite? }
  length = Math.hypot(dx, dy)
  return 0.0 unless length > 0 && length.finite?
  return 0.0 unless x >= map.bounds[0] && y >= map.bounds[1] && x <= map.bounds[2] && y <= map.bounds[3]
  dx, dy = dx / length, dy / length
  distances = []
  distances << (map.bounds[2] - x) / dx if dx > 0
  distances << (map.bounds[0] - x) / dx if dx < 0
  distances << (map.bounds[3] - y) / dy if dy > 0
  distances << (map.bounds[1] - y) / dy if dy < 0
  distance = distances.select { |v| v >= 0 }.min || 0.0
  map.walls.each do |box|
    near, far = reference_box(x, y, dx, dy, box, 0)
    distance = near if near <= far && near < distance
  end
  distance
end

def reference_door(doors, x, y, dx, dy, include_open)
  length = Math.hypot(dx, dy)
  return Float::INFINITY unless length > 0 && length.finite?
  dx, dy = dx / length, dy / length
  distance = Float::INFINITY
  doors.definitions.each_with_index do |door, i|
    next if doors.open?(i) && !include_open
    next if include_open && door[:x] == (x + 0.5).floor && door[:y] == (y + 0.5).floor
    cx, cy = door.values_at(:x, :y)
    near, far = reference_box(x, y, dx, dy, [cx - 0.5, cy - 0.5, cx + 0.5, cy + 0.5], 0)
    next if include_open && far <= 0
    distance = near if near <= far && near < distance
  end
  distance
end

random = Random.new(947)
checks = 0
['arena', 'rtr_battle_field', 'rtr_squaremap', 'rtr_sizemap'].each do |id|
  map = GameRoomDeathmatch::Maps.fetch(id)
  doors = GameRoomDeathmatch::Doors.new(map)
  doors.definitions.each_with_index { |door, i| doors.enter(door[:x], door[:y]) if i.even? }
  origins = map.spawns + map.walls.flat_map { |l, b, r, t| [[l, b], [r, t], [(l + r) / 2, (b + t) / 2]] }
  origins.concat(Array.new(100) { [random.rand * map.width - 0.5, random.rand * map.height - 0.5] })
  directions = [[1, 0], [0, 1], [-1, 0], [0, -1], [1, 1], [-1, -1], [1e-13, 1], [1, -1e-12]]
  origins.each do |x, y|
    (directions + [[random.rand - 0.5, random.rand - 0.5]]).each do |dx, dy|
      actual = map.wall_distance(x, y, dx, dy)
      assert(actual == reference_wall(map, x, y, dx, dy), "Wall ray changed on #{id}: #{[x, y, dx, dy]}")
      [false, true].each do |all|
        assert(doors.ray_distance(x, y, dx, dy, include_open: all) == reference_door(doors, x, y, dx, dy, all),
          "Door ray changed on #{id}: #{[x, y, dx, dy, all]}")
      end
      checks += 3
    end
  end
end
map = GameRoomDeathmatch::Maps.fetch('rtr_battle_field')
map.wall_distance(2, 2, 1, 1)
before = GC.stat(:total_allocated_objects)
100.times { map.wall_distance(2, 2, 1, 1) }
allocated = GC.stat(:total_allocated_objects) - before
assert(allocated < 2000, "Map ray still allocates per wall: #{allocated} objects per 100 rays")
puts "PASS #{checks} exact wall/door rays, boundaries/corners/open doors and allocation budget: #{allocated}"
