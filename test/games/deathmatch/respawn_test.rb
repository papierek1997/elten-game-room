require_relative '../../../lib/deathmatch/engine'
def assert(value, message); raise message unless value; end
engine = GameRoomDeathmatch::Engine.new(player_count: 2)
shooter, victim = engine.players
shooter.x, shooter.y, shooter.angle = 2, 2, 0
victim.x, victim.y, victim.health, victim.shield_left = 2, 4, 7, 0
engine.command(0, 'fire')
assert(victim.health == 0 && victim.respawn_left == 8.0, 'Death does not start an eight-second respawn countdown')
7.times { engine.step(1.0) }
engine.step(0.999)
assert(victim.health == 0, 'Player respawned before eight seconds elapsed')
engine.step(0.001)
assert(victim.health == 100 && victim.respawn_left == 0, 'Player did not automatically respawn at eight seconds')
assert(engine.weapon(1).id == 4 && victim.ammo == -1 && engine.inventories[1].clips == -1, 'Respawn did not select reset Fists')
puts 'PASS automatic respawn: dead before 8 seconds, alive at 8 seconds'
