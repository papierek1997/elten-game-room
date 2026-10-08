require_relative '../../../lib/deathmatch/engine'

def assert(value, message)
  raise message unless value
end

def combat_pair
  engine = GameRoomDeathmatch::Engine.new(player_count: 2)
  shooter, victim = engine.players
  shooter.x, shooter.y, shooter.angle = 4.0, 4.0, 0.0
  victim.x, victim.y = 4.0, 8.0
  shooter.shield_left = victim.shield_left = 0.0
  [engine, shooter, victim]
end
engine, shooter, victim = combat_pair
engine.command(0, 'fire')
assert(victim.health == 93, "RTR MK-14 hit should remove 7 HP, removed #{100 - victim.health}")
13.times do
  if shooter.ammo.zero?
    engine.command(0, 'reload')
    4.times { engine.step(1.0) }
  end
  engine.step(0.3)
  engine.command(0, 'fire')
end
assert(victim.health == 2 && engine.kill_sequence == 0, 'healthy player died before the fifteenth MK-14 hit')
engine.step(0.3)
engine.command(0, 'fire')
assert(victim.health == 0 && engine.kill_sequence == 1, 'fifteenth MK-14 hit was not lethal')
assert(engine.drain_kills == [{id: 1, killer: 0, victim: 1}], 'RTR damage broke durable kill accounting')
puts 'PASS RTR MK-14 7 HP damage, fifteen-hit kill and one durable kill'

engine, shooter, victim = combat_pair
assert(shooter.ammo == 50, 'MK-14 magazine does not contain fifty rounds')
engine.command(0, 'fire')
engine.step(0.1)
assert(!engine.command(0, 'fire'), 'MK-14 cooldown permits an early shot')
engine.step(0.059)
assert(engine.command(0, 'fire') && shooter.ammo == 49, 'a shot arriving 1 ms early was fired early or dropped')
engine.step(0.001)
assert(shooter.ammo == 48 && victim.health == 86, 'queued shot did not fire exactly at the cooldown boundary')
assert(engine.command(0, 'reload'), 'partly used MK-14 does not reload')
3.times { engine.step(1.0) }
engine.step(0.215)
assert(shooter.ammo == 48 && shooter.reload_left > 0, 'MK-14 reload ended before 201 ticks')
engine.step(0.001)
assert(shooter.ammo == 50 && shooter.reload_left.zero?, 'MK-14 reload did not restore fifty rounds')
engine, shooter, victim = combat_pair
shooter.angle = 180.0
engine.step(1.0, inputs: {0 => {fire: true}})
assert(shooter.ammo == 43, "held MK-14 cadence was quantized incorrectly: #{50 - shooter.ammo} shots in one second")
puts 'PASS RTR MK-14 fifty rounds, 160 ms fire interval, 3216 ms reload and held cadence'

engine, shooter, victim = combat_pair
shooter.angle = 90.0
victim.x, victim.y = 25.1, 4.0
assert(GameRoomDeathmatch::Engine.target_in_aim(engine.players, 0).nil?, 'radar acquired a player beyond rifle range')
engine.command(0, 'fire')
assert(victim.health == 100, 'MK-14 hit outside its twenty-unit ray budget')
victim.x = 23.9
engine.step(0.16)
assert(GameRoomDeathmatch::Engine.target_in_aim(engine.players, 0) == 1, 'radar missed an opponent within rifle range')
engine.command(0, 'fire')
assert(victim.health == 93, 'MK-14 missed a clear target within range')
puts 'PASS shared twenty-unit rifle/radar ray limit'
