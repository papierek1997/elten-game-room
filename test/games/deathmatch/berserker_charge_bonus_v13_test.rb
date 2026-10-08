require_relative '../../../lib/deathmatch/engine'

def assert(value, message)
  raise message unless value
end

def berserker_vs(enemy = 'soldier')
  engine = GameRoomDeathmatch::Engine.new(player_count: 2)
  engine.configure_professions(['berserker', enemy])
  engine.players.each { |player| player.shield_left = 0 }
  b, s = engine.players
  b.x, b.y, b.angle = 10, 10, 0
  s.x, s.y, s.angle = 10, 30, 180
  engine.command(0, 'weapon_select_4')
  engine.step(0.01)
  engine
end

def hit(engine, target, amount)
  engine.send(:damage, 1 - target, target, amount)
end

e = berserker_vs
b = e.players[0]
assert(e.command(0, 'ability_left'), 'Charge rejected')
hit(e, 0, 20)
assert(b.health == 90, "Charge armor did not halve damage during the charge: #{b.health}")
e.step(0.2)
hit(e, 0, 20)
assert(b.health == 80, "Charge armor did not last after the charge: #{b.health}")
e.step(0.45)
hit(e, 0, 20)
assert(b.health == 70, "Charge armor lasted longer than 0.5 s after the charge: #{b.health}")
e.step(0.1)
hit(e, 0, 20)
assert(b.health == 50, "Charge armor still active 0.55 s after the charge: #{b.health}")
puts 'PASS charge armor halves damage during the charge and 0.5 s after it'

e = berserker_vs
b, s = e.players
s.x, s.y = 10, 15.5
assert(e.command(0, 'ability_left'), 'Charge rejected')
e.step(0.2)
fx = e.snapshot['fx']
stun = fx.find { |event| event[1] == 'stun' }
assert(stun && stun[2] == 1 && stun[5] == 0, "Charge reaching the soldier did not stun him: #{fx.map { |f| f[1] }.inspect}")
s.ammo = 50
e.command(1, 'fire_release')
e.command(1, 'fire')
e.step(0.05)
assert(e.players[0].health == 100, 'A stunned player could still shoot')
e.step(0.5)
e.command(1, 'fire_release')
e.command(1, 'fire')
e.step(0.02)
assert(e.players[0].health < 100, 'Stun lasted longer than 0.5 s')
stuns = e.snapshot['fx'].count { |event| event[1] == 'stun' }
assert(stuns == 1, "One charge stunned more than once: #{stuns}")
puts 'PASS a charge that reaches an opponent stuns him for 0.5 s, once per charge'

e = berserker_vs
s = e.players[1]
s.x, s.y = 10, 25
assert(e.command(0, 'ability_left'), 'Charge rejected')
e.step(0.2)
assert(e.snapshot['fx'].none? { |event| event[1] == 'stun' }, 'A charge that ended far from the opponent stunned him')
puts 'PASS a charge that does not reach an opponent stuns nobody'

partisan = GameRoomDeathmatch::Engine.new(player_count: 2)
partisan.configure_professions(%w[partisan soldier])
partisan.players.each { |player| player.shield_left = 0 }
pa, so = partisan.players
pa.x, pa.y, pa.angle = 10, 10, 270
so.x, so.y = 10, 11
assert(partisan.command(0, 'ability_left'), 'Dodge rejected')
partisan.send(:damage, 1, 0, 20)
assert(pa.health == 80, 'Partisan dodge gained the berserker armor')
partisan.step(0.2)
assert(partisan.snapshot['fx'].none? { |event| event[1] == 'stun' }, 'Partisan dodge stunned someone')
puts 'PASS charge armor and stun belong only to the Berserker'
