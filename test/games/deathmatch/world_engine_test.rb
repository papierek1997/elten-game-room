require_relative '../../../lib/deathmatch/engine'
require_relative '../../../lib/deathmatch/maps'

def assert(value, message)
  raise message unless value
end

def advance(engine, seconds, inputs = {})
  while seconds > 0.000000001
    dt = [seconds, 1.0].min
    engine.step(dt, inputs: inputs)
    seconds -= dt
  end
end

def setup_match
  engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: GameRoomDeathmatch::Maps.fetch('rtr_arena'), seed: 3)
  engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4.0, 4.0, 0.0
  engine.players[1].x, engine.players[1].y = 4.0, 7.0
  engine.players.each { |p| p.shield_left = 0.0 }
  engine
end

def prize(engine, kind, id)
  slot = engine.presents.slots.first
  slot.x, slot.y, slot.kind, slot.weapon_id, slot.active = 4, 4, kind, id, true
  engine.step(0.001)
end

engine = setup_match
prize(engine, 1, 1)
assert(engine.players[0].health == 125, 'health present did not add twenty-five above one hundred')
prize(engine, 1, 1)
assert(engine.players[0].health == 150, 'second health present was capped')
prize(engine, 2, 1)
assert(engine.inventories[0].owned_mask[1] == 1, 'M-60 gift did not unlock that weapon')
assert(engine.weapon(0).id == 0 && engine.players[0].ammo == 50, 'new weapon gift autoselected or refilled the current rifle')
assert(engine.command(0, 'weapon_next'), 'unlocked weapon cannot be selected')
assert(engine.weapon(0).id == 1 && engine.players[0].ammo == 70, 'weapon selection did not use the M-60 record')
engine.command(0, 'fire')
assert(engine.players[1].health == 89 && engine.players[0].ammo == 69, 'found M-60 does not use original damage and ammunition')
prize(engine, 2, 1)
assert(engine.inventories[0].clips == 3 && engine.players[0].ammo == 69, 'duplicate weapon gift refilled magazine instead of adding a clip')
assert(engine.command(0, 'reload'), 'finite M-60 reserve cannot reload')
advance(engine, GameRoomDeathmatch::Weapons.fetch(1).reload_time)
assert(engine.players[0].ammo == 70 && engine.inventories[0].clips == 2, 'M-60 reload used rifle capacity or wrong reserve')
assert(engine.snapshot['p'][0][12, 3] == [1, 2, engine.inventories[0].owned_mask], 'snapshot lost actual loadout')
puts 'PASS actual engine pickups, health above100, found weapon damage, independent clips and loadout snapshot'

cells = Array.new(40, '1')
cells[3 * 5 + 2] = '-1'
map = GameRoomDeathmatch::Maps::Map.new(id: 'door_test', name: 'Door test', width: 8, height: 5,
  tile_runs: cells.chunk(&:itself).map { |tile, run| [tile, run.length] }, ambient: [], entities: [], doors: [], warnings: [])
engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
player, target = engine.players
player.x, player.y, player.angle = 3.0, 1.0, 0.0
target.x, target.y = 3.0, 3.0
player.shield_left = target.shield_left = 0.0
assert(!engine.doors.open?(0), 'original door starts open')
assert(GameRoomDeathmatch::Engine.target_in_aim(engine.players, 0, map: map, doors: engine.doors, radar: true).nil?, 'radar sees through a closed door')
engine.step(0.1, inputs: {0 => {forward: 1}})
assert(engine.doors.open?(0) && player.y > 1.5, 'attempted entry did not open and traverse in one movement')
player.y = 1.0
assert(GameRoomDeathmatch::Engine.target_in_aim(engine.players, 0, map: map, doors: engine.doors, radar: true) == 1, 'open door still blocks radar')
engine.command(0, 'fire')
assert(target.health == 100, 'basic shot passed through an open RTR door despite original ray rule')
assert(engine.snapshot['d'] == '1', 'door state is missing from snapshot')
advance(engine, 1.616)
assert(!engine.doors.open?(0), 'door never closed on the authoritative engine clock')
assert(engine.snapshot['fx'].any? { |fx| fx[1] == 'door_close' && fx[3, 2] == [3, 2] }, 'door close sound lost its source position')
engine.step(0.1, inputs: {0 => {forward: 1}})
assert(engine.doors.open?(0), 'closed door could not be reopened by another entry')
puts 'PASS actual engine automatic doors, independent timer, radar/shot distinction and positioned effects'

engine = setup_match
prize(engine, 2, 2)
engine.command(0, 'weapon_next')
assert(engine.weapon(0).id == 2, 'semi-automatic fixture did not equip SOSS-90')
advance(engine, 1.0, {0 => {fire: true}})
assert(engine.players[0].ammo == 4 && engine.players[1].health == 80, 'held semi-automatic fired more than one shot')
engine.step(0.01)
engine.step(0.01, inputs: {0 => {fire: true}})
assert(engine.players[0].ammo == 3 && engine.players[1].health == 60, 'release did not rearm semi-automatic trigger')
engine = setup_match
engine.command(0, 'weapon_next')
assert(engine.weapon(0).fire_mode == :melee, 'melee fixture did not equip fists')
engine.command(0, 'fire')
engine.step(0.143)
assert(engine.players[1].health == 100, 'melee dealt damage before the original wind-up')
engine.step(0.001)
assert(engine.players[1].health == 60 && engine.players[0].ammo == -1, 'melee impact or infinite melee ammunition is wrong')
advance(engine, 1.0)
assert(engine.players[1].health == 60, 'melee repeated without trigger release')
engine.command(0, 'fire_release')
engine.command(0, 'fire')
engine.step(0.07)
engine.command(0, 'fire_release')
engine.step(0.2)
assert(engine.players[1].health == 60, 'early melee release did not cancel the impact')
engine.command(0, 'fire')
engine.players[0].angle = 180.0
engine.step(0.144)
assert(engine.players[1].health == 60, 'melee used aim captured before the actual impact')
puts 'PASS original semi trigger rearming, melee wind-up, early cancellation and impact-time aim'

GameRoomDeathmatch::Weapons::DATA.each do |definition|
  engine = setup_match
  prize(engine, 2, definition.id) unless [0, 4, 9].include?(definition.id)
  13.times do
    break if engine.weapon(0).id == definition.id
    engine.command(0, 'weapon_next')
  end
  assert(engine.weapon(0).id == definition.id, "cannot select awarded weapon #{definition.name}")
  before = engine.players[0].ammo
  engine.command(0, 'fire')
  engine.step(0.144) if definition.fire_mode == :melee
  engine.step(0.2) if definition.id == 13
  assert(engine.players[1].health == 100 - definition.damage, "wrong integrated damage for #{definition.name}")
  assert(engine.players[0].ammo == (definition.fire_mode == :melee ? before : before - 1), "wrong integrated ammo debit for #{definition.name}")
end
engine = setup_match
engine.inventories[0].clips = 2
engine.players[0].ammo = 0
assert(engine.command(0, 'reload'), 'initial rifle spare magazine was unavailable')
advance(engine, engine.weapon(0).reload_time)
engine.players[0].ammo = 0
assert(!engine.command(0, 'reload'), 'rifle retained unlimited reserve ammunition')
prize(engine, 2, 0)
assert(engine.command(0, 'reload'), 'rifle ammunition gift did not enable another reload')
engine.add_player
assert(engine.inventories.length == 3 && engine.weapon(2).id == 0, 'late entrant lacks a separate initial loadout')
puts 'PASS all weapon attacks including arrow arrival, finite reserve, useful duplicate gift and late-join inventory'

engine = setup_match
prize(engine, 2, 1)
engine.command(0, 'fire')
engine.command(0, 'reload')
assert(engine.command(0, 'weapon_next'), 'RTR cannot switch weapons while another reloads')
assert(engine.weapon(0).id == 1 && engine.players[0].reload_left.zero?, 'rifle reload blocked an independent M-60')
engine.command(0, 'fire')
engine.command(0, 'reload')
advance(engine, GameRoomDeathmatch::Weapons.fetch(0).reload_time)
assert(engine.players[0].reload_left > 0 && engine.players[0].ammo == 69, 'inactive rifle completion refilled the active M-60')
engine.command(0, 'weapon_previous')
assert(engine.weapon(0).id == 0 && engine.players[0].reload_left.zero? && engine.players[0].ammo == 50, 'inactive rifle did not finish reloading')
engine.command(0, 'weapon_next')
advance(engine, 0.8)
assert(engine.players[0].reload_left.zero? && engine.players[0].ammo == 70, 'second weapon reload was lost while inactive')
engine.players[1].health = 7
engine.command(0, 'weapon_previous')
engine.command(0, 'fire')
advance(engine, 8.0)
assert(engine.weapon(1).id == 4 && engine.players[1].health == 100, 'original respawn did not select fists with one hundred health')
puts 'PASS independent background reloads, switching during reload and original fists respawn'

engine = setup_match
slot = engine.presents.slots.first
slot.x, slot.y, slot.kind, slot.weapon_id, slot.active = 5, 4, 1, 1, true
engine.step(0.001)
cue = engine.snapshot['fx'].find { |fx| fx[1] == 'health_take' }
assert(cue && cue[3, 2] == [5, 4], 'pickup audio moved from the original gift position to the collector')
puts 'PASS pickup effects preserve the collected slot coordinates'
