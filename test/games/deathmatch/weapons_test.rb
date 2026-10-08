def assert(value, message)
  raise message unless value
end

path = File.expand_path('../../../lib/deathmatch/weapons.rb', __dir__)
assert(File.file?(path), 'the original weapon definitions are missing')
require_relative '../../../lib/deathmatch/weapons'

weapons = GameRoomDeathmatch::Weapons
mk14 = weapons.fetch(0)
assert(mk14.name == 'MK-14' && mk14.damage == 7 && mk14.range == 20, 'MK-14 base combat values differ from the original')
assert(mk14.fire_interval == 10 * 0.016 && mk14.reload_time == 201 * 0.016, 'MK-14 timing lost the explicit sixteen-millisecond approximation')
assert([mk14.magazine_size, mk14.initial_ammo, mk14.initial_clips, mk14.pickup_clips] == [50, 50, 4, 2], 'MK-14 ammunition units changed')
assert(mk14.fire_mode == :auto && mk14.audio_id == 'mk14', 'MK-14 mode or audio identifier changed')
puts 'PASS original MK-14 definition'

expected = [
  ['MK-14', 7, 20, 10, 201, 50, 50, 4, 2, :auto, 'mk14'],
  ['M-60', 11, 35, 6, 251, 70, 70, 2, 1, :auto, 'm60'],
  ['SOSS-90', 20, 25, 24, 51, 5, 5, 20, 10, :semi, 'soss90'],
  ['MG-4', 9, 33, 3, 31, 15, 15, 5, 5, :auto, 'mg4'],
  ['Fists', 40, 5, 10, 101, -1, -1, -1, 0, :melee, 'fists'],
  ['Doom-90', 25, 40, 31.25, 201, 50, 50, 9, 1, :semi, 'doom90'],
  ['Shotgun', 30, 40, 45, 41, 2, 2, 25, 50, :semi, 'shotgun'],
  ['MP-5', 15, 50, 6, 187.5, 25, 25, 3, 3, :auto, 'mp5'],
  ['AK-47', 11, 45, 4, 93.75, 90, 90, 2, 1, :auto, 'ak47'],
  ['Knife', 40, 5, 30, 26, -1, -1, -1, 0, :melee, 'knife'],
  ['M16', 9, 40, 7, 251, 150, 150, 1, 1, :auto, 'm16'],
  ['MJ420', 10, 40, 5, 101, 40, 40, 2, 1, :auto, 'mj420'],
  ['Goliat', 15, 40, 8.125, 200, 100, 100, 3, 1, :auto, 'uncle_susi']
]
expected.each_with_index do |row, id|
  definition = weapons.fetch(id)
  name, damage, range, fire_ticks, reload_ticks, capacity, ammo, clips, pickup, mode, audio = row
  actual = [definition.name, definition.damage, definition.range, definition.fire_interval,
    definition.reload_time, definition.magazine_size, definition.initial_ammo,
    definition.initial_clips, definition.pickup_clips, definition.fire_mode, definition.audio_id]
  wanted = [name, damage, range, fire_ticks * 0.016, reload_ticks * 0.016,
    capacity, ammo, clips, pickup, mode, audio]
  assert(actual == wanted && definition.id == id, "weapon #{id} differs from byte-verified initializer: #{actual.inspect}")
end
puts 'PASS all thirteen original weapon definitions'

assert(GameRoomDeathmatch.const_defined?(:Inventory), 'inventory is missing')
inventory = GameRoomDeathmatch::Inventory.new
assert(inventory.active_id == 0 && inventory.weapon.equal?(weapons.fetch(0)), 'inventory does not select its MK-14 definition')
assert(inventory.owned_mask == ((1 << 0) | (1 << 4) | (1 << 9)), 'initial ownership must be exactly MK-14, Fists and Knife')
assert(inventory.ammo == 50 && inventory.clips == 4, 'inventory lost original initial ammunition')
inventory.ammo = 17
inventory.clips = 7
assert(inventory.ammo == 17 && inventory.clips == 7, 'active ammunition cannot be synchronized by the engine')
other = GameRoomDeathmatch::Inventory.new
assert(other.ammo == 50 && other.clips == 4, 'players share ammunition storage')
puts 'PASS independent inventories and active ammunition synchronization'

assert(inventory.respond_to?(:switch), 'owned-weapon switching is missing')
assert(inventory.switch(1) == 4 && inventory.weapon.name == 'Fists', 'switch skips initial Fists')
assert(inventory.ammo == -1 && inventory.clips == -1, 'Fists must retain unlimited-ammo sentinels')
assert(inventory.switch(1) == 9 && inventory.weapon.name == 'Knife', 'switch skips initial Knife')
assert(inventory.ammo == -1 && inventory.clips == -1, 'Knife must retain unlimited-ammo sentinels')
assert(inventory.switch(1) == 0 && inventory.ammo == 17 && inventory.clips == 7, 'switching refilled MK-14 or lost its personal clips')
assert(inventory.switch(-1) == 9 && inventory.switch(-1) == 4 && inventory.switch(-1) == 0, 'reverse switching does not wrap over owned weapons')
puts 'PASS owned-weapon cycling and per-weapon ammunition retention'

assert(inventory.respond_to?(:pickup), 'original weapon pickups are missing')
assert(inventory.pickup(0) == :ammo && inventory.ammo == 17 && inventory.clips == 9, 'duplicate MK-14 must add two clips without filling the magazine')
initial_mask = inventory.owned_mask
[4, 9].each { |id| assert(inventory.pickup(id) == :none, 'melee pickup incorrectly grants a reward') }
assert(inventory.owned_mask == initial_mask && inventory.ammo == 17 && inventory.clips == 9, 'melee pickup changed inventory')
(0..12).each do |id|
  next if [0, 4, 9].include?(id)
  assert(inventory.pickup(id) == :weapon, "first pickup #{id} does not unlock the weapon")
  assert(inventory.active_id == 0 && inventory.ammo == 17 && inventory.clips == 9, 'first pickup autoselects or overwrites the active record')
  assert((inventory.owned_mask & (1 << id)) != 0, 'unlocked weapon is absent from the ownership mask')
end
(1..12).each do |id|
  assert(inventory.switch(1) == id, 'newly owned weapons do not enter the cycle in ID order')
  definition = weapons.fetch(id)
  assert(inventory.ammo == definition.initial_ammo && inventory.clips == definition.initial_clips, "first unlock #{id} did not preserve its initialized record")
  next if [4, 9].include?(id)
  inventory.ammo -= 1
  before = inventory.ammo
  assert(inventory.pickup(id) == :ammo && inventory.ammo == before, 'duplicate pickup refilled a magazine')
  assert(inventory.clips == definition.initial_clips + definition.pickup_clips, "duplicate #{id} awarded wrong personal clips")
end
assert(inventory.switch(1) == 0 && inventory.ammo == 17 && inventory.clips == 9, 'other-weapon pickups overwrote MK-14 ammunition')
assert(other.owned_mask == initial_mask && other.clips == 4, 'pickup affected another player')
puts 'PASS first unlocks, all duplicate awards and no melee reward'

fresh = GameRoomDeathmatch::Inventory.new
fresh.clips = 2
assert(fresh.respond_to?(:can_reload?), 'finite clip reloading is missing')
assert(!fresh.can_reload? && !fresh.start_reload && !fresh.finish_reload, 'a full magazine or an unstarted reload grants free ammunition')
fresh.ammo = 0
assert(fresh.can_reload? && fresh.start_reload, 'an empty magazine with two clips cannot reload')
assert(fresh.clips == 1 && fresh.ammo == 0, 'reload must deduct exactly one clip and defer the fill')
assert(!fresh.can_reload? && !fresh.start_reload && fresh.clips == 1, 'a pending reload consumed a second clip')
assert(fresh.finish_reload && fresh.ammo == 50 && fresh.clips == 1, 'reload completion failed to fill the original capacity')
fresh.ammo = 13
assert(!fresh.can_reload? && !fresh.start_reload && !fresh.finish_reload && fresh.ammo == 13, 'the original clips > 1 rule was relaxed or finish can be replayed')
fresh.pickup(0)
assert(fresh.can_reload? && fresh.start_reload && fresh.finish_reload, 'personal-clip pickup did not enable a new reload')
[4, 9].each do |id|
  assert(fresh.switch(1) == id, 'melee reload fixture selected wrong weapon')
  fresh.clips = 3
  fresh.ammo = -2
  assert(!fresh.can_reload? && !fresh.start_reload, 'melee is reloadable even with artificial positive clips')
end
puts 'PASS finite clips, guarded reload start and deferred completion'

[-1, 17, 100, '0', nil, 0.0].each do |id|
  rejected = false
  begin
    weapons.fetch(id)
  rescue KeyError
    rejected = true
  end
  assert(rejected, "invalid weapon #{id.inspect} silently resolved to a real weapon")
  before = [inventory.owned_mask, inventory.active_id, inventory.ammo, inventory.clips]
  assert(inventory.pickup(id) == :none, 'invalid weapon pickup should grant nothing')
  assert(before == [inventory.owned_mask, inventory.active_id, inventory.ammo, inventory.clips], 'invalid pickup changed inventory')
end
[0, 2, -2, nil, 'next', 1.0].each do |direction|
  before = inventory.active_id
  assert(inventory.switch(direction).nil? && inventory.active_id == before, 'invalid direction changed the weapon')
end
puts 'PASS strict IDs and non-mutating invalid operations'

m16_inventory = GameRoomDeathmatch::Inventory.new
m16_inventory.pickup(10)
assert(m16_inventory.switch(-1) == 10, 'M16 does not enter reverse cycle')
assert(m16_inventory.ammo == 150 && !m16_inventory.can_reload?, 'M16 must start with a full 150-round magazine and only one clip')
m16_inventory.ammo = 100
m16_inventory.pickup(10)
assert(m16_inventory.start_reload && m16_inventory.ammo == 100, 'M16 first reload starts from its non-capacity initial magazine')
assert(m16_inventory.switch(1) == 0 && m16_inventory.ammo == 50, 'selection during reload corrupts another magazine')
assert(m16_inventory.finish_reload && m16_inventory.ammo == 50, 'reload completion filled the currently selected gun instead of the original one')
assert(m16_inventory.switch(-1) == 10 && m16_inventory.ammo == 150 && m16_inventory.clips == 1, 'M16 reload did not use its distinct 150-round capacity')
m16_inventory.ammo = 7
m16_inventory.switch(1)
m16_inventory.pickup(10)
m16_inventory.switch(-1)
assert(m16_inventory.ammo == 7 && m16_inventory.clips == 2, 'inactive duplicate pickup overwrote ammunition or selected the weapon')
m16_inventory.clips = 1_000_000
m16_inventory.pickup(10)
assert(m16_inventory.clips == 1_000_001, 'pickup silently capped the original uncapped reserve')
(0..12).each do |id|
  definition = weapons.fetch(id)
  assert(definition.frozen? && definition.name.frozen? && definition.audio_id.frozen?, 'a shared definition can be mutated across players')
end
puts 'PASS M16 capacity, reload ownership, inactive pickups and immutable definitions'
