require_relative '../../../lib/deathmatch/engine'

def assert(value, message)
  raise message unless value
end

def near(expected, actual, message)
  assert((expected - actual).abs < 0.000001, "#{message}: expected #{expected}, got #{actual}")
end

[[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [-1, -1], [0.5, 0]].each do |forward, strafe|
  engine = GameRoomDeathmatch::Engine.new(player_count: 2)
  player = engine.players[0]
  player.x, player.y = 5.0, 12.0
  engine.step(0.5, inputs: {0 => {forward: forward, strafe: strafe}})
  distance = Math.hypot(player.x - 5.0, player.y - 12.0)
  near(3.0 * [Math.hypot(forward, strafe), 1.0].min, distance, "movement #{[forward, strafe].inspect} is not six units per second")
end
near(6.0, GameRoomDeathmatch::Engine::MOVE_SPEED, 'movement has no named six-unit default')
puts 'PASS Deathmatch speed: six units per second, all movement axes, normalized diagonals and fractional input'
