require_relative '../../../lib/deathmatch/presents'
require_relative '../../../lib/deathmatch/maps'
require_relative '../../support/assertions'

include GameRoomTest::Assertions

class ReferencePresents < GameRoomDeathmatch::Presents
  def collect(players)
    @slots.each_with_index.filter_map do |item, index|
      next unless item.active
      seat = players.each_index.find do |index|
        player = players[index]
        player.health > 0 && Math.hypot(player.x - item.x, player.y - item.y) < 2.0 &&
          (!@professions || @professions[index] && (item.kind != 2 || GameRoomDeathmatch::Professions.allowed?(@professions[index], item.weapon_id)))
      end
      next if seat.nil?
      item.active, item.ready_at = false, @time + RESPAWN_TIME
      id = if item.kind == 3
        weapons = GameRoomDeathmatch::Professions.weapons(@professions[seat]) -
          GameRoomDeathmatch::Professions::COMMON.select { |weapon| [4, 9].include?(weapon) }
        weapons.fetch(item.weapon_id % weapons.length)
      else
        item.weapon_id
      end
      [index, seat, item.kind, id]
    end
  end
end

Player = Struct.new(:x, :y, :health)
map = GameRoomDeathmatch::Maps.fetch('rtr_squaremap')
random = Random.new(88)
[false, true].each do |professions|
  seed = 78
  actual_random, reference_random = Random.new(seed), Random.new(seed)
  actual = GameRoomDeathmatch::Presents.new(map, random: actual_random)
  reference = ReferencePresents.new(map, random: reference_random)
  if professions
    actual.professions = reference.professions = [*GameRoomDeathmatch::Professions::IDS, nil].cycle.take(8)
  end
  100.times do |iteration|
    assert(actual.advance(31) == reference.advance(31), 'Respawn order differs')
    players = Array.new(8) { Player.new(random.rand(6), random.rand(6), random.rand(3) == 0 ? 0 : 100) }
    distance = [2.0, 2.0.prev_float, Math.sqrt(2), 0.0][iteration % 4]
    players[0].x, players[0].y, players[0].health = distance, 0.0, 100
    players[1].x, players[1].y, players[1].health = distance, 0.0, 100
    item = GameRoomDeathmatch::Presents::Item.new(0, 0, 2, 12, true, 0)
    actual.slots[0], reference.slots[0] = item.dup, item.dup
    assert(actual.collect(players) == reference.collect(players), 'Pickup winner, strict radius or profession changed')
    assert(actual.slots.map(&:to_a) == reference.slots.map(&:to_a), 'Pickup changed slot state or cooldown')
    assert(actual.state == reference.state, 'Serialization differs')
  end
  assert(actual_random.rand == reference_random.rand, 'Pickup optimization consumed RNG')
end

module CountPickupHypot
  attr_accessor :pickup_calls
  def hypot(*)
    self.pickup_calls = pickup_calls.to_i + 1
    super
  end
end
Math.singleton_class.prepend(CountPickupHypot)
pool = GameRoomDeathmatch::Presents.new(map)
pool.advance(31)
players = Array.new(8) { Player.new(-100.0, -100.0, 100) }
pool.collect(players)
assert(Math.pickup_calls.to_i.zero?, 'Distant pickup pairs still calculate Euclidean distance')
puts 'PASS 200 reference pickup/respawn comparisons, profession/winner/radius/state/RNG and distant-pair budget'
