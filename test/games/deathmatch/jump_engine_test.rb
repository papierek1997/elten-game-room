require_relative '../../../lib/deathmatch/engine'

def assert(value, message)
  raise message unless value
end

def close_to(actual, expected, message)
  assert((actual - expected).abs < 0.00000001, "#{message}: #{actual} != #{expected}")
end

engine = GameRoomDeathmatch::Engine.new(player_count: 2)
player = engine.players.first
before = player.to_a
assert(engine.command(0, 'jump'), 'A living grounded player could not jump')
close_to(player.jump_left, 41 * 0.016, 'Air time differs from the derived 16 ms tick design')
close_to(player.jump_cooldown, (41 + 26) * 0.016, 'Jump readiness excludes post-landing recovery')
assert(player.to_a.first(10) == before.first(10), 'Jump changed legacy player fields')
assert(engine.snapshot['p'].first.length == 15 && engine.snapshot['p'].first.values_at(10, 11) == [player.jump_left.round(3), player.jump_cooldown.round(3)], 'Snapshot lost the jump timers before the appended loadout')
assert(engine.snapshot['fx'].last[1] == 'jump', 'Takeoff has no one-shot effect')
assert(!engine.command(0, 'jump'), 'An airborne player could jump twice')
engine.step(40 * 0.016)
assert(player.jump_left > 0, 'Jump landed before the derived 41st tick')
engine.step(0.016)
assert(player.jump_left.zero?, 'Jump did not land at the derived 41st tick')
assert(engine.snapshot['fx'].count { |fx| fx[1] == 'land' } == 1, 'Landing was not emitted exactly once')
close_to(player.jump_cooldown, 26 * 0.016, 'Recovery did not start at landing')
engine.step(25 * 0.016)
assert(!engine.command(0, 'jump'), 'Jump was accepted before the recovery boundary')
engine.step(0.016)
assert(engine.command(0, 'jump'), 'Jump remained blocked after recovery')
seat = engine.add_player
assert(engine.players[seat].jump_left.zero? && engine.players[seat].jump_cooldown.zero?, 'A late entrant did not start grounded')
puts 'PASS jump takeoff, derived 41/26 tick timing, double-jump rejection, landing, recovery and appended snapshot fields'

engine = GameRoomDeathmatch::Engine.new(player_count: 3)
engine.players.each_with_index do |p, seat|
  p.x, p.y, p.shield_left = 3.0, 2.0 + seat * 3, 0.0
end
assert(engine.command(1, 'jump'), 'Target could not take off')
assert(!engine.command(1, 'fire'), 'An airborne command fired the rifle')
engine.step(0.1, inputs: {1 => {fire: true}})
assert(engine.players[1].ammo == 50, 'Held airborne fire consumed ammunition')
assert(engine.snapshot['fx'].none? { |fx| %w[shot empty].include?(fx[1]) }, 'Airborne fire emitted a shot or empty cue')
[engine.players, engine.snapshot['p']].each do |rows|
  assert(GameRoomDeathmatch::Engine.target_in_aim(rows, 0) == 2, 'A jumping target blocked the grounded player behind it')
  assert(GameRoomDeathmatch::Engine.target_in_aim(rows, 1) == 2, 'An airborne shooter lost target acquisition')
end
assert(engine.command(0, 'fire'), 'A grounded shooter could not fire')
assert(engine.players[1].health == 100 && engine.players[2].health == 93, 'Ordinary fire did not pass through the jumping target')
engine.step(41 * 0.016 - 0.1)
assert(GameRoomDeathmatch::Engine.target_in_aim(engine.players, 0) == 1, 'Landing did not restore first-hit geometry')
assert(engine.command(1, 'fire') && engine.players[1].ammo == 49, 'Landing did not restore firing during recovery')
engine.command(0, 'fire')
assert(engine.players[1].health == 93, 'A landed player could not be damaged')
legacy = engine.snapshot['p'].map { |row| row.first(10) }
assert(GameRoomDeathmatch::Engine.target_in_aim(legacy, 0) == 1, 'Legacy snapshot rows were not treated as grounded')
puts 'PASS airborne command/held fire suppression, ammunition, ray pass-through, shared snapshot radar geometry and landing damage'

engine = GameRoomDeathmatch::Engine.new(player_count: 2)
engine.command(0, 'jump')
engine.step(0.6, inputs: {0 => {forward: 1}})
close_to(engine.players[0].y, 2 + 6 * 0.6, 'Jump changed normal forward movement')
assert(engine.snapshot['fx'].none? { |fx| fx[1] == 'step' }, 'Flight emitted footsteps')
engine.step(0.056)
engine.step(0.01, inputs: {0 => {forward: 1}})
assert(engine.snapshot['fx'].none? { |fx| fx[1] == 'step' }, 'Landing accumulated airborne footstep distance')
engine.step(0.3, inputs: {0 => {forward: 1}})
assert(engine.snapshot['fx'].any? { |fx| fx[1] == 'step' }, 'Grounded movement did not resume footsteps')
[[10.0, 6.5, 0], [2.0, 23.5, 0], [31.5, 2.0, 90]].each do |x, y, angle|
  grounded = GameRoomDeathmatch::Engine.new(player_count: 2)
  jumping = GameRoomDeathmatch::Engine.new(player_count: 2)
  [grounded, jumping].each do |world|
    world.players[0].x, world.players[0].y, world.players[0].angle = x, y, angle
  end
  jumping.command(0, 'jump')
  [grounded, jumping].each { |world| world.step(0.6, inputs: {0 => {forward: 1}}) }
  assert(jumping.players[0].to_a.first(3) == grounded.players[0].to_a.first(3), 'Jump bypassed a pillar or perimeter collision')
  assert(jumping.walkable?(jumping.players[0].x, jumping.players[0].y), 'Jump ended inside a wall')
end
coarse = GameRoomDeathmatch::Engine.new(player_count: 2)
fine = GameRoomDeathmatch::Engine.new(player_count: 2)
[coarse, fine].each { |world| world.command(0, 'jump') }
coarse.step(1.0)
100.times { fine.step(0.01) }
close_to(coarse.players[0].jump_cooldown, fine.players[0].jump_cooldown, 'Recovery depends on frame partitioning')
assert(coarse.snapshot['fx'].count { |fx| fx[1] == 'land' } == 1, 'A large step repeated landing')
puts 'PASS normal airborne XY movement and collisions, flight footstep suppression, grounded footsteps and frame-independent recovery'

engine = GameRoomDeathmatch::Engine.new(player_count: 2)
shooter, victim = engine.players
shooter.x, shooter.y = 3.0, 2.0
victim.x, victim.y, victim.health, victim.shield_left = 3.0, 5.0, 7, 0.0
engine.command(1, 'jump')
engine.step(41 * 0.016)
assert(victim.jump_cooldown > 0, 'Death reset test missed the recovery window')
engine.command(0, 'fire')
assert(victim.health.zero? && engine.drain_kills.length == 1, 'Test did not produce a real lethal hit')
assert(victim.jump_left.zero? && victim.jump_cooldown.zero?, 'Death retained jump state')
assert(!engine.command(1, 'jump'), 'A dead player jumped')
8.times { engine.step(1.0, inputs: {1 => {fire: true}}) }
assert(victim.health == 100 && victim.jump_left.zero? && victim.jump_cooldown.zero?, 'Respawn retained jump state')
assert(!engine.command(1, 'jump'), 'Respawn bypassed the existing release guard')
engine.step(0.01)
assert(engine.command(1, 'jump'), 'Neutral input did not release the respawn jump guard')
victim.health, victim.respawn_left = 0, 0.01
engine.step(0.01)
assert(victim.jump_left.zero? && victim.jump_cooldown.zero?, 'Respawn did not reset an interrupted flight')
assert(engine.snapshot['fx'].last[1] == 'spawn', 'Interrupted flight produced a phantom landing after respawn')
[nil, -1, 2, '0'].each { |seat| assert(!engine.command(seat, 'jump'), 'An invalid seat jumped') }
puts 'PASS real death and respawn reset both jump timers, reject dead/invalid seats and preserve release-required input'
