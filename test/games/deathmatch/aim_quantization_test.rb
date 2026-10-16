require_relative 'support/aim_v13'

engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: DeathmatchAimV13.map)
random = Random.new(20261010)
locks = 0
250.times do
  distance = 2 + random.rand * 15
  bearing = random.rand * 360
  engine.players[0].x, engine.players[0].y = 20 + random.rand * 0.01, 20 + random.rand * 0.01
  radians = bearing * Math::PI / 180
  engine.players[1].x = engine.players[0].x + distance * Math.sin(radians)
  engine.players[1].y = engine.players[0].y + distance * Math.cos(radians)
  edge = Math.asin(0.7 / distance) * 180 / Math::PI
  [-edge - 0.01, -edge + 0.001, -edge + 0.2, 0, edge - 0.2, edge - 0.001, edge + 0.01].each do |offset|
    engine.players[0].angle = (bearing + offset) % 360
    precise = engine.snapshot['p']
    assert(precise.map { |row| row.first(3) } == engine.players.map { |player| player.to_a.first(3) },
      'Host geometry was rounded before aiming')
    wire = precise.map { |row| row.map { |value| value.is_a?(Float) ? value.round(2) : value } }
    wire.each { |row| row[2] %= 360 }
    target = GameRoomDeathmatch::AimAssist.target(wire, 0, map: engine.map, approximate: true)
    next unless target
    locks += 1
    assert(GameRoomDeathmatch::Engine.target_in_aim(engine.players, 0, map: engine.map) == target,
      'Quantized boundary announced a stationary target the actual shot would miss')
  end
end
assert(locks >= 500, "Quantization margin suppressed normal targeting: #{locks}")

# Do not prefer a safely centered opponent behind a tangent nearer opponent.
engine = GameRoomDeathmatch::Engine.new(player_count: 3, map: DeathmatchAimV13.map)
engine.players[0].x, engine.players[0].y, engine.players[0].angle = 10, 10, 0
engine.players[1].x, engine.players[1].y = 10.695, 12
engine.players[2].x, engine.players[2].y = 10, 15
rows = engine.snapshot['p']
assert(GameRoomDeathmatch::AimAssist.target(rows, 0, map: engine.map) == 1, 'Nearest-target fixture invalid')
assert(GameRoomDeathmatch::AimAssist.target(rows, 0, map: engine.map, approximate: true).nil?,
  'Approximate cue skipped a nearer marginal opponent')
puts "PASS 1750 static aiming/rounding cases, #{locks} real locks, precise host geometry and nearest-target protection"
