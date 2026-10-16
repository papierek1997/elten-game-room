require_relative '../../../lib/deathmatch/engine'
require_relative '../../../lib/deathmatch/maps'

def assert(value, message)
  raise message unless value
end

def engine_for(*professions, map: nil)
  engine = GameRoomDeathmatch::Engine.new(player_count: professions.length, map: map)
  engine.configure_professions(professions)
  engine.players.each_with_index { |player, i| player.x, player.y, player.angle, player.shield_left = 4 + i * 4, 4, 0, 0 }
  engine
end

def advance(engine, seconds, inputs = {})
  whole = seconds.floor
  whole.times { engine.step(1, inputs: inputs) }
  engine.step(seconds - whole, inputs: inputs)
end

def shoot(engine, shooter, victim, health: nil)
  actor, target = engine.players.values_at(shooter, victim)
  actor.x, actor.y, actor.angle = 4, 4, 0
  target.x, target.y, target.shield_left = 4, 7, 0
  target.health = health if health
  engine.command(shooter, 'fire_release')
  engine.command(shooter, 'fire')
  engine.step((3.0 - 0.7) / 30) if engine.weapon(shooter).id == 13
end

cases = {}
cases['global weapon definitions'] = -> do
  w = GameRoomDeathmatch::Weapons
  assert(w.fetch(4).range == 5 && w.fetch(9).range == 5, 'Melee range')
  assert(w.fetch(5).values_at(4, 6, 7, 8) == [0.5, 50, 50, 9], 'Doom-90')
  assert(w.fetch(3).values_at(5, 8, 9) == [31 * 0.016, 5, 5], 'MG-4')
  assert(w.fetch(12).values_at(1, 2, 3, 4, 5, 6, 8) == ['Goliat', 15, 40, 0.13, 3.2, 100, 3], 'Goliat')
end
cases['profession health, movement, start loadout and slots'] = -> do
  ids = %w[soldier berserker partisan mercenary]
  slots = [[0, nil, 2, nil, 4, 5, 6, 7, 8, 9, 10, 11], [0, 1, 2, nil, 4, 5, 6, 7, 8, 9, 10, nil],
    [13, 14, 2, 15, 4, 5, 6, 16, nil, 9, nil, nil], [0, 1, 2, 3, 4, 5, 6, 12, 8, 9, nil, nil]]
  ids.each_with_index { |id, i| assert(GameRoomDeathmatch::Professions.fetch(id)[:slots] == slots[i], 'Profession weapon list/key slot contract') }
  e = engine_for(*ids)
  e.players.each_with_index do |p, i|
    assert(p.health == [100, 100, 100, 125][i], 'Health')
    assert(e.weapon(i).id == [0, 0, 13, 0][i], 'Starting weapon')
    assert(e.inventories[i].owned_mask == ((1 << [0, 0, 13, 0][i]) | (1 << 4) | (1 << 9)), 'Initial ownership')
    before = p.y
    e.step(0.1, inputs: {i => {forward: 1}})
    assert((p.y - before - [0.6, 0.6, 0.71, 0.48][i]).abs < 1e-8, 'Movement speed')
    allowed = GameRoomDeathmatch::Professions.weapons(ids[i])
    GameRoomDeathmatch::Weapons::DATA.each do |w|
      result = e.inventories[i].pickup(w.id)
      assert(result == :none, 'Disallowed weapon acquired') unless allowed.include?(w.id)
    end
    GameRoomDeathmatch::Professions.fetch(ids[i])[:slots].each_with_index do |weapon, slot|
      old = e.weapon(i).id
      e.command(i, "weapon_select_#{slot}")
      assert(e.weapon(i).id == (weapon || old), 'Slot mapped to the wrong profession weapon')
    end
  end
end
cases['new weapon definitions and bow ammunition'] = -> do
  expected = [[13, 'Bow', 30, 40, 2.5, 0.0, 1, 30, 1, 10],
    [14, 'Revolver', 37, 25, 0.7, 2.5, 6, 6, 6, 3],
    [15, 'Sniper rifle', 49, 70, 1.95, 4.3, 5, 5, 4, 3],
    [16, 'Throwing knives', 40, 15, 0.6, 1.0, 5, 5, 3, 3]]
  expected.each do |row|
    actual = GameRoomDeathmatch::Weapons.fetch(row[0]).to_a.first(10).map { |value| value.is_a?(Float) ? value.round(8) : value }
    assert(actual == row, "New weapon #{row[0]}")
  end
  e = engine_for('partisan', 'soldier')
  shoot(e, 0, 1)
  assert(e.players[0].ammo == 29 && !e.command(0, 'reload'), 'Bow ammunition/reload')
  e.inventories[0].pickup(13)
  assert(e.inventories[0].ammo == 39, 'Bow present does not add ten arrows')
end
cases['berserker reload tiers are captured at reload start'] = -> do
  [[75, 1.0], [74, 0.8], [50, 0.8], [49, 0.5], [30, 0.5], [29, 0.3]].each do |health, factor|
    e = engine_for('berserker', 'soldier')
    p = e.players[0]
    p.health, p.ammo = health, 0
    assert(e.command(0, 'reload'), 'Reload rejected')
    expected = e.weapon(0).reload_time * factor
    assert((p.reload_left - expected).abs < 1e-8, 'Reload tier')
    p.health = 100
    e.step(0.1)
    assert((p.reload_left - expected + 0.1).abs < 1e-8, 'Reload duration changed after healing')
  end
end
cases['berserker reduction, melee, kill heal and timed rage'] = -> do
  e = engine_for('soldier', 'berserker')
  shoot(e, 0, 1, health: 49)
  assert(e.players[1].health == 43, 'Below-50 damage reduction')
  e.command(1, 'weapon_select_4')
  e.players[1].health = 20
  shoot(e, 1, 0, health: 50)
  e.step(0.15)
  assert(e.players[0].health.zero?, 'Berserker melee bonus did not kill')
  assert(e.players[1].health == 50, 'Kill heal')
  assert(e.snapshot['fx'].any? { |fx| fx[1] == 'rage' }, 'Missing roar event')
  p = e.players[1]
  p.x, p.y, p.angle = 4, 4, 0
  before = p.y
  e.step(0.1, inputs: {1 => {forward: 1}})
  assert((p.y - before - 0.72).abs < 1e-8, 'Rage speed')
  advance(e, 3)
  before = p.y
  e.step(0.1, inputs: {1 => {forward: 1}})
  assert((p.y - before - 0.6).abs < 1e-8, 'Rage did not expire')
end
cases['charge weapon restriction, range, cooldown and wall collision'] = -> do
  e = engine_for('berserker', 'soldier')
  assert(!e.command(0, 'ability_left'), 'Charged with a firearm')
  e.command(0, 'weapon_select_4')
  assert(e.command(0, 'ability_left'), 'Charge rejected')
  assert(!e.command(0, 'fire'), 'Attack during charge')
  e.step(0.2)
  assert((e.players[0].y - 9).abs < 1e-8, 'Charge is not five fields')
  assert(!e.command(0, 'ability_left'), 'Charge cooldown ignored')
  advance(e, 7.8)
  p = e.players[0]
  p.x, p.y, p.angle = 4, 1, 180
  assert(e.command(0, 'ability_left'), 'Charge did not recover at eight seconds')
  e.step(0.2)
  assert(p.y >= 0.35 && p.y < 0.5, 'Charge crossed a wall')
end
cases['berserker kill healing never removes health collected above the cap'] = -> do
  e = engine_for('berserker', 'soldier')
  e.players[0].health = 400
  e.command(0, 'weapon_select_4')
  shoot(e, 0, 1, health: 50)
  e.step(0.15)
  assert(e.players[1].health.zero?, 'High-health Berserker did not kill')
  assert(e.players[0].health == 410, 'Kill healing discarded bonus health')
  assert(GameRoomDeathmatch::CombatState.decode(e.snapshot['c'], 2)[0][3] > 0, 'Bonus health prevented rage')
end
cases['dodge shared cooldown, facing, no fire and wall stop'] = -> do
  e = engine_for('partisan', 'soldier')
  p = e.players[0]
  p.x, p.y, p.angle = 4, 4, 90
  assert(e.command(0, 'ability_left'), 'Dodge rejected')
  assert(!e.command(0, 'fire'), 'Fired in dodge')
  e.step(0.2)
  assert((p.y - 9).abs < 1e-8 && (p.x - 4).abs < 1e-8, 'Dodge is not facing-relative')
  assert(!e.command(0, 'ability_right'), 'Dodge directions do not share cooldown')
  advance(e, 3.8)
  p.x, p.y, p.angle = 1, 4, 180
  assert(e.command(0, 'ability_right'), 'Dodge cooldown')
  e.step(0.2)
  assert(p.x >= 0.35 && p.x < 0.5, 'Dodge crossed wall')
end
cases['bow poison ticks, reset, expiry and poison kill credit'] = -> do
  e = engine_for('partisan', 'soldier')
  shoot(e, 0, 1)
  assert(e.players[1].health == 70, 'Bow damage')
  advance(e, 1.99)
  assert(e.players[1].health == 70, 'Early poison tick')
  e.step(0.01)
  assert(e.players[1].health == 67, 'Missing 3 HP poison tick')
  advance(e, 0.5)
  shoot(e, 0, 1, health: 100)
  assert(e.players[1].health == 70, 'Second arrow')
  advance(e, 20)
  assert(e.players[1].health == 55, 'Poison reset stacked damage or wrong duration')
  assert(GameRoomDeathmatch::CombatState.decode(e.snapshot['c'], 2)[1][5].zero?, 'Poison did not expire')
  shoot(e, 0, 1, health: 32)
  advance(e, 5)
  assert(e.drain_kills == [{id: 1, killer: 0, victim: 1}], 'Poison kill attribution')
  assert(e.players[0].kills == 1 && e.players[1].deaths == 1, 'Poison frag/death accounting')
end
cases['mercenary entrench timing, turn, move and jump'] = -> do
  e = engine_for('soldier', 'mercenary')
  e.step(0.99)
  shoot(e, 0, 1)
  assert(e.players[1].health == 118, 'Entrenched too early')
  e.step(0.01, inputs: {1 => {turn: 1}})
  advance(e, 0.2)
  shoot(e, 0, 1)
  assert(e.players[1].health == 112, 'Entrenchment did not reduce damage')
  e.step(0.1, inputs: {1 => {forward: 1}})
  assert(GameRoomDeathmatch::CombatState.decode(e.snapshot['c'], 2)[1][4].zero?, 'Moving did not end entrenchment')
  advance(e, 1)
  e.command(1, 'jump')
  assert(GameRoomDeathmatch::CombatState.decode(e.snapshot['c'], 2)[1][4].zero?, 'Jump did not end entrenchment')
end
cases['sniper stationary-only and audible throwing knives'] = -> do
  e = engine_for('partisan', 'soldier')
  e.inventories[0].pickup(15)
  e.command(0, 'weapon_select_3')
  e.step(0.01, inputs: {0 => {forward: 1}})
  ammo = e.players[0].ammo
  assert(!e.command(0, 'fire') && e.players[0].ammo == ammo, 'Moving sniper fired')
  e.step(0.01)
  shoot(e, 0, 1)
  assert(e.players[1].health == 51, 'Stopped sniper could not fire')
  e.inventories[0].pickup(16)
  e.command(0, 'weapon_select_7')
  old = e.snapshot['fx'].map(&:first).max
  shoot(e, 0, 1, health: 100)
  effects = e.snapshot['fx'].select { |fx| fx[0] > old }
  assert(e.players[1].health == 60, 'Thrown knife damage')
  assert(effects.any? { |fx| fx[1] == 'knife_hit' } && effects.any? { |fx| fx[1] == 'shot_16' } && effects.none? { |fx| fx[1] == 'ricochet' }, 'Throw/impact audio events')
end
cases['profession presents, medkits, poison cure and doubled ammunition'] = -> do
  map = GameRoomDeathmatch::Maps.fetch('rtr_arena')
  %w[soldier berserker partisan mercenary].each do |id|
    e = engine_for(id, 'partisan', map: map)
    p = e.players[0]
    p.health = 30
    e.send(:apply_poison, 1, 0)
    item = e.presents.slots.first
    item.x, item.y, item.kind, item.active = p.x, p.y, 1, true
    e.step(0.01)
    assert(p.health == (id == 'berserker' ? 35 : 55), 'Medkit amount')
    poison = GameRoomDeathmatch::CombatState.decode(e.snapshot['c'], 2)[0][5]
    assert(poison.zero? == (id == 'partisan'), 'Medkit poison cure policy')
    item.kind, item.weapon_id, item.active = 2, id == 'mercenary' ? 13 : 3, true
    e.step(0.01)
    assert(item.active, 'Foreign drop was consumed')
    36.times do |seed|
      item.kind, item.weapon_id, item.active = 3, seed, true
      e.step(0.01)
      allowed_mask = GameRoomDeathmatch::Professions.weapons(id).sum { |w| 1 << w }
      assert((e.inventories[0].owned_mask & ~allowed_mask).zero?, 'Present awarded a foreign weapon')
    end
  end
  inventory = GameRoomDeathmatch::Inventory.new('mercenary')
  inventory.pickup(3)
  inventory.select(3)
  assert(inventory.clips == 5, 'MG-4 initial ownership')
  inventory.pickup(3)
  assert(inventory.clips == 15, 'MG-4 present not doubled to ten magazines')
end
failures = []
cases.each do |name, test|
  begin
    test.call
    puts "PASS #{name}"
  rescue StandardError => error
    failures << name
    warn "FAIL #{name}: #{error.class}: #{error.message}"
  end
end
raise "#{failures.length} profession combat cases failed" unless failures.empty?
