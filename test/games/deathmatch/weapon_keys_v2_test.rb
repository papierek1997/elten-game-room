require_relative '../../support/background_help_native'
require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/weapons'
require_relative '../../../lib/deathmatch/engine'
module GameSurfaces; module ActionEmitter; end; end
require_relative '../../../lib/game_surfaces/deathmatch_surface'
GameRoomTestLocalization.use_language('en') if defined?(BinaryRulesLoad)

weapons = GameRoomDeathmatch::Weapons
assert(weapons.const_defined?(:SELECT_COMMANDS), 'Fixed weapon selection commands are missing')
expected_commands = (0..16).to_h { |id| ["weapon_select_#{id}", id] }
assert(weapons::SELECT_COMMANDS == expected_commands && weapons::SELECT_COMMANDS.frozen? &&
  weapons::SELECT_COMMANDS.keys.all?(&:frozen?), 'Weapon selection commands are not the finite canonical IDs 0..16')

state = ->(inventory) { Marshal.load(Marshal.dump(inventory.instance_variables.to_h { |name| [name, inventory.instance_variable_get(name)] })) }
inventory = GameRoomDeathmatch::Inventory.new
assert(inventory.respond_to?(:select), 'Direct weapon selection by fixed ID is missing')
assert(inventory.select(4) == 4 && inventory.weapon.name == 'Fists' && inventory.ammo == -1, 'Owned Fists cannot be selected directly')
assert(inventory.select(9) == 9 && inventory.weapon.name == 'Knife', 'Owned Knife cannot be selected directly')
assert(inventory.select(0) == 0 && inventory.ammo == 50 && inventory.clips == 4, 'Direct MK-14 selection lost its record')
inventory.ammo, inventory.clips = 17, 5
[4, 9, 4].each { |id| inventory.select(id) }
assert(inventory.select(0) == 0 && inventory.ammo == 17 && inventory.clips == 5, 'Direct selection refilled or shared MK-14 ammunition')
[1, 2, 3, 5, 6, 7, 8, 10, 11, 12, -1, 13, 2**70, '1', 1.0, 1r, nil, true, :one, [1]].each do |id|
  before = state.call(inventory)
  assert(inventory.select(id).nil?, "Unavailable or non-canonical weapon #{id.inspect} was selected")
  assert(state.call(inventory) == before, "Rejected weapon #{id.inspect} mutated the inventory")
end
inventory.ammo = 3
assert(inventory.start_reload, 'Current-selection fixture could not start a reload')
before = state.call(inventory)
assert(inventory.select(0) == 0 && state.call(inventory) == before, 'Selecting the current weapon was not an exact no-op')
assert(inventory.finish_reload(0) && inventory.ammo == 50, 'A current no-op selection lost the pending reload')
puts 'PASS Inventory fixed IDs: owned direct selection, strict rejection, no-op current and per-weapon records'

forward, reverse = GameRoomDeathmatch::Inventory.new, GameRoomDeathmatch::Inventory.new
(1..12).each { |id| forward.pickup(id) }
12.downto(1) { |id| reverse.pickup(id) }
assert(forward.owned_mask == reverse.owned_mask && forward.active_id == 0 && reverse.active_id == 0, 'Pickup order changed ownership or autoselected')
(0..12).each do |id|
  assert(forward.select(id) == id && reverse.select(id) == id && forward.weapon.equal?(weapons.fetch(id)) &&
    reverse.weapon.equal?(weapons.fetch(id)), "Pickup order moved weapon #{id} away from its fixed ID")
end
puts 'PASS reverse pickup order keeps every fixed weapon ID'

engine = GameRoomDeathmatch::Engine.new(player_count: 2)
alice, bob = engine.players
alice.x, alice.y, alice.angle, alice.shield_left = 3.0, 3.0, 0.0, 0.0
bob.x, bob.y, bob.health, bob.shield_left = 3.0, 4.5, 1_000, 0.0
frozen = -> { Marshal.dump(engine) }
draws = -> { engine.snapshot['fx'].select { |fx| fx[1] == 'weapon_draw' && fx[2] == 0 } }
before = frozen.call
[1, 2, 3, 5, 6, 7, 8, 10, 11, 12].each do |id|
  assert(engine.command(0, "weapon_select_#{id}") == false, "Engine selected unowned weapon #{id}")
end
['weapon_select_13', 'weapon_select_-1', 'weapon_select_01', 'weapon_select_1 ', 'WEAPON_SELECT_1', :weapon_select_4,
  'weapon_select_4.0', 'weapon_select', nil, 4].each do |name|
  assert(engine.command(0, name) == false, "Engine accepted non-canonical selection #{name.inspect}")
end
assert(engine.command(0, 'weapon_select_0') == false, 'Selecting the current weapon was reported as a change')
assert(frozen.call == before, 'Rejected or current weapon selection mutated the Engine')
puts 'PASS Engine rejects unowned/non-canonical selections and treats the current weapon as an exact no-op'

assert(engine.command(0, 'fire') && alice.ammo == 49, 'MK-14 fixture shot failed')
mk14_cooldown = engine.instance_variable_get(:@cooldowns)[0]
12.downto(1) { |id| engine.inventories[0].pickup(id) }
assert(engine.command(0, 'weapon_select_1') && engine.weapon(0).id == 1 && alice.ammo == 70, 'M-60 direct selection failed')
assert(engine.instance_variable_get(:@cooldowns)[0].zero? && draws.call.last[5] == 1, 'Direct selection inherited MK-14 cooldown or drew the wrong weapon')
assert(engine.command(0, 'fire') && alice.ammo == 69 && engine.snapshot['fx'].any? { |fx| fx[1] == 'shot_1' }, 'Selection followed by fire did not use M-60')
assert(engine.command(0, 'weapon_select_0') && alice.ammo == 49 && engine.instance_variable_get(:@cooldowns)[0] == mk14_cooldown,
  'Returning to MK-14 lost its ammunition or cooldown')
assert(engine.command(0, 'reload') && alice.reload_left > 0 && engine.inventories[0].clips == 3, 'MK-14 reload fixture failed')
assert(engine.command(0, 'weapon_select_1') && alice.reload_left.zero? && alice.ammo == 69, 'M-60 inherited MK-14 reload state')
4.times { engine.step(1.0) }
assert(engine.command(0, 'weapon_select_0') && alice.ammo == 50 && alice.reload_left.zero? && engine.inventories[0].clips == 3,
  'Background MK-14 reload was lost by direct selection')
(1..12).each do |id|
  definition = GameRoomDeathmatch::Weapons.fetch(id)
  assert(engine.command(0, "weapon_select_#{id}") && engine.weapon(0).id == id, "Weapon #{id} did not keep its fixed selection ID")
  expected_ammo = id == 1 ? 69 : definition.initial_ammo
  assert(alice.ammo == expected_ammo && draws.call.last[5] == id, "Weapon #{id} selection drew the wrong record")
end
puts 'PASS Engine direct IDs 0..12 after reverse pickups, per-weapon ammo/reload/cooldown and select-then-fire'

assert(engine.command(0, 'weapon_select_4') && engine.command(0, 'fire'), 'Fists windup fixture failed')
assert(engine.instance_variable_get(:@melee_left)[0], 'Fists windup did not start')
windup = frozen.call
assert(engine.command(0, 'weapon_select_4') == false && frozen.call == windup, 'Selecting current Fists canceled its windup')
assert(engine.command(0, 'weapon_select_9') && engine.instance_variable_get(:@melee_left)[0].nil?, 'Knife selection kept the Fists windup')
health = bob.health
engine.step(0.5)
assert(bob.health == health, 'An old melee windup completed on the newly selected Knife')
alice.health = 0
dead = frozen.call
assert(engine.command(0, 'weapon_select_0') == false && frozen.call == dead, 'A dead player selected a weapon')
alice.health = 100
engine.instance_variable_get(:@needs_release)[0] = true
guarded = frozen.call
assert(engine.command(0, 'weapon_select_0') == false && frozen.call == guarded, 'Selection bypassed the respawn release guard')
engine.instance_variable_get(:@needs_release)[0] = false
assert(engine.command(0, 'weapon_select_12') && engine.weapon(0).id == 12, 'Owned Uncle-Susi is unavailable through the direct model')
puts 'PASS Engine melee swap cancellation, current windup no-op, death/release guards and direct ID 12 model'

KEY_IDS = [[0x31, 0], [0x32, 1], [0x33, 2], [0x34, 3], [0x35, 4], [0x36, 5], [0x37, 6], [0x38, 7], [0x39, 8],
  [0x30, 9], [0xBD, 10], [0xBB, 11]].freeze
clock = Struct.new(:now).new(0.0)
driver = DeathmatchClientTest::KeyboardDriver.new(clock)
$native_tutorial_driver = driver
EltenAPI::KeyboardState.reset
spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
  viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
surface = GameSurfaces::DeathmatchSurface.new(spec)
field = surface.fields.first
tips = field.instance_variable_get(:@customtips)
expected_tips = ['1: select MK-14.', '2: select M-60.', '3: select SOSS-90.', '4: select MG-4.', '5: select Fists.',
  '6: select Doom-90.', '7: select Shotgun.', '8: select MP-5.', '9: select AK-47.', '0: select Knife.',
  '-: select M16.', '=: select MJ420.']
assert(tips.select { |tip| tip.match?(/\A[0-9=-]: select /) } == expected_tips, "Fixed weapon key tips are missing or reordered: #{tips.inspect}")
assert(tips.include?('[: select the previous weapon.') && tips.include?(']: select the next weapon.'), 'Bracket cycling tips disappeared')
assert(tips.none? { |tip| tip.include?('Uncle-Susi') }, 'A non-original direct Uncle-Susi key was documented')
chat = EditBox.new('Chat', text: 'Keep this text', quiet: true)
form = GameRoomUI::Form.new([field, chat], quiet: true)
form.game_room_background_help_enabled = true
form.focus
step = ->(events = [], held = []) { driver.frame(form, events, held: held); surface.input(form) }
tap = ->(key, modifiers = []) do
  modifiers.map { |code| [code, true, driver.state([code])] } +
    [[key, true, driver.state(modifiers + [key])], [key, false]] + modifiers.reverse.map { |code| [code, false] }
end
KEY_IDS.each do |key, id|
  command = "weapon_select_#{id}"
  step.call
  input = step.call(tap.call(key))
  assert(input[:commands] == [command] && !input[:fire], "Quick native tap of key #{key} did not select only weapon #{id}")
  assert(surface.input(form)[:commands].empty?, "Key #{key} selection was consumed twice")
  step.call
  assert(step.call([[key, true, driver.state([key])]], [key])[:commands] == [command], "Held key #{key} missed its first selection")
  5.times { assert(step.call([[key, :repeat, driver.state([key])]], [key])[:commands].empty?, "Held key #{key} repeated its selection") }
  surface.clear_input
  assert(step.call([], [key])[:commands].empty?, "Focus recovery reused held key #{key}")
  step.call([[key, false]])
  [[0x10], [0x11], [0xA2], [0xA3], [0x12], [0x5B], [0x5C], [0xA2, 0x10]].each do |modifiers|
    input = step.call(tap.call(key, modifiers))
    assert(input[:commands].empty? && !input[:fire], "Modified key #{key} with #{modifiers.inspect} selected a weapon or fired")
    step.call
  end
  [0xA2, 0xA3].each do |control|
    step.call([[control, true, driver.state([control])]], [control])
    input = step.call([[key, true, driver.state([control, key])]], [control, key])
    assert(input[:commands].empty? && !input[:fire], "Ctrl-fire plus key #{key} selected a weapon or kept firing")
    step.call([[key, false]], [control])
    step.call([[control, false]])
    step.call
  end
  name = key == 0xBD ? :minus : (key == 0xBB ? nil : (key - 0x30).to_s.to_sym)
  assert(field.key_processed(name) && field.key_processed(:"key_#{name}"), "Native key #{name} event was not claimed by the arena") if name
end
puts 'PASS native 1..9, 0, - and = taps select fixed IDs 0..11 once, without repeat, focus reuse or modifier chords'

[0x60, 0x61, 0x69, 0x6D, 0x6B, 0xBC, 0xBE].each do |key|
  step.call
  assert(step.call(tap.call(key))[:commands].empty?, "Unrelated key #{key} selected a weapon")
end
step.call
input = step.call(tap.call(0x32) + tap.call(0x4B))
assert(input[:commands] == ['weapon_select_1'] && input[:fire], 'Same-frame selection and firing tap lost one action')
[[0xDB, 'weapon_previous'], [0xDD, 'weapon_next']].each do |key, command|
  step.call
  assert(step.call(tap.call(key))[:commands] == [command], 'Bracket cycling stopped working beside fixed keys')
end
step.call(tap.call(0x09))
assert(form.fields[form.index].equal?(chat), 'Native Tab did not reach chat')
assert(step.call(tap.call(0x31))[:commands].empty?, 'A digit typed in chat selected a weapon')
step.call([[0x33, true, driver.state([0x33])]], [0x33])
step.call([[0x10, true], [0x09, true]], [0x10, 0x09, 0x33])
assert(form.fields[form.index].equal?(field), 'Native Shift+Tab did not return to the arena')
assert(step.call([[0x10, false], [0x09, false]], [0x33])[:commands].empty?, 'A digit held in chat selected on focus return')
step.call([[0x33, false]])
assert(step.call(tap.call(0x33))[:commands] == ['weapon_select_2'], 'A fresh digit after chat did not select')
assert(chat.text == 'Keep this text', 'Arena weapon keys changed the chat draft')
surface.deactivate_input
assert(step.call(tap.call(0x31))[:commands].empty?, 'An inactive arena selected a weapon')
surface.activate_input
step.call
form.show_game_room_help
assert(step.call(tap.call(0x31))[:commands].empty?, 'Background help navigation selected a weapon')
puts 'PASS numpad/unrelated keys, same-frame select+fire, brackets, chat, inactive surface and help guards'
