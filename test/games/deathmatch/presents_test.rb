require_relative '../../../lib/deathmatch/maps'
require_relative '../../../lib/deathmatch/presents' if File.file?(File.expand_path('../../../lib/deathmatch/presents.rb', __dir__))

def assert(value, message)
  raise message unless value
end

assert(defined?(GameRoomDeathmatch::Presents), 'map-configured presents are missing')
map = GameRoomDeathmatch::Maps.fetch('rtr_squaremap')
presents = GameRoomDeathmatch::Presents.new(map, random: Random.new(1))
assert(presents.slots.length == 128, 'squaremap loot was incorrectly capped by its floor count')
assert(presents.slots.none?(&:active), 'fresh match presents appeared before the original server delay')
presents.advance(30.0)
assert(presents.slots.none?(&:active), 'loot spawned at the strict thirty-second boundary')
spawned = presents.advance(0.001)
assert(spawned.length == 128 && presents.slots.all?(&:active), 'configured present pool failed to spawn after thirty seconds')
assert(presents.slots.all? { |item| map.surface_at(item.x, item.y).to_i > 0 }, 'a present spawned outside positive floor')
assert(presents.slots.map { |item| [item.x, item.y] }.uniq.length < 128, 'overlapping presents were silently removed')
assert(presents.slots.any? { |item| item.kind == 1 } && presents.slots.any? { |item| item.kind == 2 }, 'ordinary loot lost health or weapon prizes')
assert(presents.slots.all? { |item| item.kind == 1 ? item.weapon_id == 1 : item.weapon_id.between?(0, 11) }, 'loot invented an unsupported prize')
assert(GameRoomDeathmatch::Presents.new(GameRoomDeathmatch::Maps.fetch('rtr_sizemap')).slots.empty?, 'zero-loot map received presents')
puts 'PASS map-configured pool, strict initial delay, overlapping slots and original prize ranges'

Player = Struct.new(:x, :y, :health)
presents.slots.each { |item| item.active = false }
item = presents.slots.first
item.x, item.y, item.kind, item.weapon_id, item.active = 2, 2, 1, 1, true
players = [Player.new(4, 2, 100), Player.new(2, 2, 0)]
assert(presents.collect(players).empty?, 'pickup accepted exact distance two or a dead player')
players[0].x = 3.999
second = presents.slots[1]
second.x, second.y, second.kind, second.weapon_id, second.active = 2, 2, 2, 0, true
players[1].health = 100
awards = presents.collect(players)
assert(awards == [[0, 0, 1, 1], [1, 0, 2, 0]], 'overlapping loot was not awarded once in slot order')
assert(presents.collect(players).empty?, 'another player collected the same slots again')
presents.advance(30.0)
assert(!item.active && !second.active, 'collected presents returned at exactly thirty seconds')
presents.advance(0.001)
assert(item.active && second.active, 'collected presents never respawned')
puts 'PASS automatic strict pickup radius, simultaneous overlaps, one collector and strict respawn delay'

state = presents.state
assert(state.bytesize == 640, 'full 128-slot pool does not fit its compact wire budget')
decoded = GameRoomDeathmatch::Presents.decode(state, map)
assert(decoded == presents.slots.map { |slot| slot.active ? [slot.x, slot.y, slot.kind, slot.weapon_id] : nil }, 'compact loot state changed positions or prize types')
['', state[0...-1], state + '0', '!' * 640, 'z' * 640, '0' * 639 + "\n"].each do |invalid|
  rejected = false
  begin
    GameRoomDeathmatch::Presents.decode(invalid, map)
  rescue ArgumentError
    rejected = true
  end
  assert(rejected, 'malformed loot state bypassed validation')
end
GameRoomDeathmatch::Maps.all.each do |original|
  pool = GameRoomDeathmatch::Presents.new(original, random: Random.new(3))
  pool.advance(30.01)
  decoded = GameRoomDeathmatch::Presents.decode(pool.state, original)
  assert(decoded.length == pool.slots.length, 'map-specific loot count changed in transit')
  assert(decoded.compact.all? { |x, y, _, _| original.surface_at(x, y).to_i > 0 }, 'rectangular-map loot escaped the real positive floor')
end
puts 'PASS compact lossless 128-slot wire state, strict decoding and every original map'

before = presents.slots.length
index = presents.drop(2.2, 2.1, 7)
assert(index.is_a?(Integer) && index.between?(0, before - 1), 'death drop selected a nonexistent slot')
assert(presents.slots.length == before, 'death drop created an extra loot pool')
assert(GameRoomDeathmatch::Presents.decode(presents.state, map)[index] == [2, 2, 2, 7], 'death drop lost the actual equipped weapon')
assert(GameRoomDeathmatch::Presents.new(GameRoomDeathmatch::Maps.fetch('rtr_sizemap')).drop(1, 1, 0).nil?, 'zero-loot map gained an unreachable slot-zero drop')
puts 'PASS death drops reuse configured slots without slot zero or additional pool'
