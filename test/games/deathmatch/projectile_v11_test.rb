require_relative '../../../lib/deathmatch/engine'
require_relative '../../../lib/deathmatch/maps'

def assert(value, message)
  raise message unless value
end

def arena
  map = GameRoomDeathmatch::Maps::Map.new(id: 'arrows', name: 'Arrows', width: 60, height: 60,
    tile_runs: [['1', 3600]], doors: [], loot_header: '0', ambient: [], entities: [], warnings: [])
  engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
  engine.configure_professions(%w[partisan soldier])
  engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4, 4, 0
  engine.players[1].x, engine.players[1].y = 4, 34
  engine.players.each { |p| p.shield_left = 0 }
  engine
end

e = arena
e.command(0, 'fire')
assert(e.players[1].health == 100, 'Bow is still instantaneous')
assert(GameRoomDeathmatch::CombatState.decode(e.snapshot['c'], 2)[1][5].zero?, 'Poison applied at release')
e.step(0.5)
assert(e.players[1].health == 100 && (e.snapshot['a'][0][3] - 19).abs < 0.01, 'Arrow speed is not 30 fields/s')
e.step(0.5)
assert(e.players[1].health == 70 && GameRoomDeathmatch::CombatState.decode(e.snapshot['c'], 2)[1][5] == 1, 'Arrival did not apply damage and poison')
assert(e.snapshot['a'][0][4] == 1 && e.snapshot['a'][0][6] == 1, 'Player impact was not synchronized')

e = arena
e.command(0, 'fire')
e.step(0.9, inputs: {1 => {strafe: 1}})
e.step(0.4)
assert(e.players[1].health == 100, 'Projectile kept its release-time target after it moved')

e = arena
e.players[0].x, e.players[0].y, e.players[0].angle = 4, 4, 180
e.command(0, 'fire')
e.step(0.2)
assert(e.snapshot['a'][0][4] == 2 && e.snapshot['a'][0][6] == 1, 'Border impact missing')
assert(e.snapshot['fx'].none? { |fx| fx[1] == 'ricochet' }, 'Arrow emitted a firearm ricochet')

e = arena
e.command(0, 'fire')
2.times { e.step(1) }
e.step(0.49)
assert(e.snapshot['fx'].none? { |fx| fx[1] == 'bow_ready' }, 'Bow ready before 2.5 seconds')
e.step(0.02)
assert(e.snapshot['fx'].count { |fx| fx[1] == 'bow_ready' } == 1, 'Bow readiness missing or duplicated')
e.step(0.2)
assert(e.snapshot['fx'].count { |fx| fx[1] == 'bow_ready' } == 1, 'Ready repeated each frame')
e.command(0, 'weapon_select_4')
e.command(0, 'weapon_select_0')
assert(e.snapshot['fx'].count { |fx| fx[1] == 'bow_ready' } == 2, 'Ready bow selection not announced')
puts 'PASS arrow travel, moving targets, arrival poison, border impact, no ricochet and bow ready boundary'

e = arena
e.command(0, 'fire')
e.command(0, 'weapon_select_4')
5.times { e.step(1) }
assert(e.snapshot['fx'].count { |fx| fx[1] == 'bow_ready' } == 1, 'Holstered bow did not become ready')

e = arena
e.send(:apply_poison, 0, 1)
60.times { e.step(1) }
effects = e.snapshot['fx']
assert(e.players[1].health == 85, 'Natural expiry lost one of the five three-point poison ticks')
assert(effects.count { |fx| fx[1] == 'poison_expired' } == 1, 'Natural expiry audio missing')
assert(effects.rindex { |fx| fx[1] == 'poison_tick' } < effects.index { |fx| fx[1] == 'poison_expired' }, 'Expiry preceded last tick')
e = arena
e.send(:apply_poison, 0, 1)
e.send(:clear_poison, 1, 'poison_cure')
60.times { e.step(1) }
assert(e.snapshot['fx'].none? { |fx| fx[1] == 'poison_expired' }, 'Cure emitted natural expiry')
e = arena
e.players[1].health = 15
e.send(:apply_poison, 0, 1)
60.times { e.step(1) }
assert(e.snapshot['fx'].none? { |fx| fx[1] == 'poison_expired' }, 'Lethal last tick emitted natural expiry')
e = arena
e.command(0, 'ability_left')
e.step(0.2)
assert(e.snapshot['fx'].map { |fx| fx[1] }.values_at(-2, -1) == %w[dodge land], 'Dodge did not reuse landing event')
puts 'PASS holstered bow readiness, final tick before natural expiry, no cue on cure/death and dodge landing'
