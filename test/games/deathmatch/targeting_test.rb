require_relative '../../../lib/deathmatch/engine'

def assert(value, message)
  raise message unless value
end

engine = GameRoomDeathmatch::Engine.new(player_count: 3)
engine.players.each { |player| player.shield_left = 0.0 }
engine.players[0].x, engine.players[0].y = 4.0, 4.0
engine.players[1].x, engine.players[1].y = 4.65, 8.0
engine.players[2].x, engine.players[2].y = 4.0, 12.0
assert(GameRoomDeathmatch::Engine.respond_to?(:target_in_aim), 'combat has no shared target-acquisition query')
state = engine.snapshot
assert(GameRoomDeathmatch::Engine.target_in_aim(engine.players, 0) == 1, 'query misses the nearest forgiving hitscan target')
assert(GameRoomDeathmatch::Engine.target_in_aim(state['p'], 0) == 1, 'snapshot target differs from engine target')
assert(state == engine.snapshot, 'target query mutates combat state')
engine.command(0, 'fire')
shot = engine.snapshot['fx'].reverse.find { |fx| fx[1] == 'shot' }
assert(shot[5] == 1 && engine.players[1].health == 93 && engine.players[2].health == 100, 'query and shooting disagree on the first target')
puts 'PASS Deathmatch shared targeting: nearest forgiving hitscan target in engine and snapshot without mutation'
cases = [
  ['behind', [4, 4, 0], [[4, 2, 100, 0]], nil],
  ['outside aim radius', [4, 4, 0], [[4.701, 8, 100, 0]], nil],
  ['inside aim radius', [4, 4, 0], [[4.699, 8, 100, 0]], 1],
  ['first pillar', [8, 8, 90], [[12, 8, 100, 0]], nil],
  ['second pillar', [20, 16, 90], [[24, 16, 100, 0]], nil],
  ['central pillar', [16, 10, 0], [[16, 14, 100, 0]], nil],
  ['perimeter', [4, 4, 0], [[4, 25, 100, 0]], nil],
  ['nearer target wins', [4, 4, 0], [[4, 12, 100, 0], [4, 8, 100, 0]], 2],
  ['corpse does not block', [4, 4, 0], [[4, 8, 0, 0], [4, 12, 100, 0]], 2],
  ['shielded target blocks', [4, 4, 0], [[4, 8, 100, 1.5], [4, 12, 100, 0]], 1],
  ['target before pillar', [6, 8, 90], [[8, 8, 100, 0], [12, 8, 100, 0]], 1]
]
cases.each do |name, origin, opponents, expected|
  instance = GameRoomDeathmatch::Engine.new(player_count: opponents.length + 1)
  shooter = instance.players[0]
  shooter.x, shooter.y, shooter.angle = origin
  opponents.each_with_index do |(x, y, health, shield), index|
    player = instance.players[index + 1]
    player.x, player.y, player.health, player.shield_left = x, y, health, shield
  end
  state = instance.snapshot
  [instance.players, state['p']].each do |players|
    actual = GameRoomDeathmatch::Engine.target_in_aim(players, 0)
    assert(actual == expected, "#{name}: expected #{expected.inspect}, got #{actual.inspect}")
  end
  assert(instance.snapshot == state, "#{name}: query changed the snapshot")
  instance.command(0, 'fire')
  shot = instance.snapshot['fx'].reverse.find { |fx| fx[1] == 'shot' }
  assert(shot[5] == expected, "#{name}: weapon and acquisition query diverged")
  if name == 'shielded target blocks'
    assert(instance.players.all? { |player| player.health == 100 }, 'shielded foreground target allows damage behind it')
  end
end
[nil, -1, 3, '0', 0.0].each do |seat|
  assert(GameRoomDeathmatch::Engine.target_in_aim(engine.players, seat).nil?, 'invalid viewer acquired a target')
end
engine.players[0].health = 0
assert(GameRoomDeathmatch::Engine.target_in_aim(engine.players, 0).nil?, 'dead viewer acquired a target')
puts "PASS Deathmatch targeting: #{cases.length} geometric cases, walls, nearer targets, corpses, shields and invalid/dead viewers"
