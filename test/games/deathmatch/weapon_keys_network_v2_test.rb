require_relative '../../support/background_help_native'
require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'
module GameSurfaces; module ActionEmitter; end; end
require_relative '../../../lib/game_surfaces/deathmatch_surface'

KEY_IDS = [[0x31, 0], [0x32, 1], [0x33, 2], [0x34, 3], [0x35, 4], [0x36, 5], [0x37, 6], [0x38, 7], [0x39, 8],
  [0x30, 9], [0xBD, 10], [0xBB, 11]].freeze
weapons = GameRoomDeathmatch::Weapons
assert(weapons.const_defined?(:KEY_SELECT_COMMANDS) && weapons::KEY_SELECT_COMMANDS == (0..11).to_h { |id| ["weapon_select_#{id}", id] } &&
  weapons::KEY_SELECT_COMMANDS.frozen?, 'Keyboard selection commands are not exactly the original twelve slots')
client = GameRoomDeathmatch::Client
assert((weapons::KEY_SELECT_COMMANDS.keys - client::LIFE_COMMANDS).empty? && (weapons::KEY_SELECT_COMMANDS.keys - client::COMMANDS).empty? &&
  !client::COMMANDS.include?('weapon_select_12'), 'Selection commands are not life-bound or the network accepts a non-original key')

class WeaponKeyNetworkCase
  attr_reader :h, :driver, :form, :surface, :host, :guest, :engine, :session
  def initialize(viewers: %w[Alice Bob Watcher], players: %w[Alice Bob])
    @h = DeathmatchClientTest::Harness.new(native: true, players: players, viewers: viewers,
      engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
    @h.advance(100)
    @driver = DeathmatchClientTest::KeyboardDriver.new(@h)
    $native_tutorial_driver = @driver
    EltenAPI::KeyboardState.reset
    spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: players,
      viewer: 1, scores: [0] * players.length, deaths: [0] * players.length, finished: false, can_join: false)
    @surface = GameSurfaces::DeathmatchSurface.new(spec)
    @form = GameRoomUI::Form.new(@surface.fields, quiet: true)
    @form.focus
    @host, @guest = @h.clients.values_at('Alice', 'Bob')
    @guest.attach_view(@form, @surface)
    @engine = @host.engine
    @session = @h.native_bus.sessions['Bob']
    5.times { step }
    @engine.players.each { |player| player.shield_left = 0.0 }
  end
  def step(events = [], held = [])
    @driver.frame(@form, events, held: held)
    @h.native_bus.finish
    @host.frame
  end
  def tap(key, modifiers = [])
    modifiers.map { |code| [code, true, @driver.state([code])] } +
      [[key, true, @driver.state(modifiers + [key])], [key, false]] + modifiers.reverse.map { |code| [code, false] }
  end
  def press(events, settle: 6)
    @guest.instance_variable_set(:@next_send, @h.now + 0.04)
    step(events)
    settle.times { step }
  end
  def reliable
    @session.reliable_sent.to_a.map { |data, _| JSON.parse(data) }
  end
  def weapon_state(seat = 1)
    Marshal.dump([@engine.inventories[seat], @engine.players[seat].to_a,
      %i[@cooldowns @armed @command_fire @melee_left @reloads @weapon_cooldowns].map { |name| @engine.instance_variable_get(name)[seat] }])
  end
  def draws(seat = 1)
    @engine.snapshot['fx'].count { |fx| fx[1] == 'weapon_draw' && fx[2] == seat }
  end
  def body(command, life: 0)
    input = JSON.parse(@session.sent.last.first)['d']
    {'action' => 'command', 'command' => command, 'g' => input['g'], 'r' => input['r'], 'aim' => [0, 0.0], 'life' => life}
  end
  def close; @h.close; end
end

c = WeaponKeyNetworkCase.new
begin
  engine, bob = c.engine, c.engine.players[1]
  12.downto(1) { |id| engine.inventories[1].pickup(id) }
  KEY_IDS.rotate(1).each do |key, id|
    c.press(c.tap(key))
    assert(engine.weapon(1).id == id && c.guest.snapshot['p'][1][12] == id,
      "Off-cadence native key #{key} did not select fixed weapon #{id} on the host and in the guest snapshot")
  end
  packets = c.reliable
  assert(packets.map { |p| p.dig('d', 'command') } == KEY_IDS.rotate(1).map { |_, id| "weapon_select_#{id}" },
    'Native weapon keys did not produce exactly one ordered reliable selection each')
  assert(packets.all? { |p| p.dig('d', 'aim') == [0, 0.0] && p.dig('d', 'life') == 0 }, 'A reliable weapon selection was not life-bound')
  assert(c.session.sent.all? { |data, _| JSON.parse(data).dig('d', 'i').length == 3 }, 'Weapon selection leaked into the replaceable movement lane')
  puts 'PASS native guest 1..9, 0, - and = -> real EventChannel -> Engine: fixed IDs 0..11 after reverse pickups, one life-bound command each'

  alice = engine.players[0]
  alice.x, alice.y, alice.health = 3.0, 5.0, 1_000
  bob.x, bob.y, bob.angle = 3.0, 2.0, 0.0
  c.press(c.tap(0x4B))
  assert(bob.ammo == 49 && alice.health == 993, 'MK-14 fixture shot failed')
  20.times { c.step }
  sent = c.reliable.length
  c.press(c.tap(0x52) + c.tap(0x32) + c.tap(0x4B))
  commands = c.reliable.drop(sent).map { |p| p.dig('d', 'command') }
  assert(commands == %w[reload weapon_select_1 fire fire_release], "Same-frame reload/select/fire lost ordering: #{commands.inspect}")
  assert(engine.weapon(1).id == 1 && bob.ammo == 69 && alice.health == 982,
    'Same-frame selection and fire did not fire the newly selected M-60 exactly once')
  assert(engine.inventories[1].instance_variable_get(:@ammo)[0] == 49 && engine.instance_variable_get(:@reloads)[1][0] > 0,
    'Same-frame selection lost the MK-14 reload or ammunition')
  230.times { c.step }
  c.press(c.tap(0x31))
  assert(engine.weapon(1).id == 0 && bob.ammo == 50 && bob.reload_left.zero? && engine.inventories[1].clips == 3,
    'Background MK-14 reload did not complete after direct re-selection')
  puts 'PASS native same-frame reload -> select -> fire ordering, per-weapon reload and ammunition through the real lane'

  before, draws = c.weapon_state, c.draws
  c.press(c.tap(0x31))
  assert(c.weapon_state == before && c.draws == draws, 'Reselecting the current weapon over the network mutated combat state')
  c.press(c.tap(0x35))
  wire = c.session.reliable_sent.last.first
  c.press(c.tap(0x30))
  assert(engine.weapon(1).id == 9, 'Knife selection fixture failed')
  2.times { c.h.native_bus.sessions['Alice'].deliver_event('Bob', wire) }
  6.times { c.step }
  assert(engine.weapon(1).id == 9, 'A duplicate reliable Fists selection was applied again')
  owned = engine.inventories[1].owned_mask
  engine.inventories[1].pickup(12)
  invalid = ['weapon_select_12', 'weapon_select_13', 'weapon_select_01', 'weapon_select_-1', 'weapon_select_4 ',
    'Weapon_select_4', 'weapon_select_4.0'].map { |name| c.body(name) }
  valid = c.body('weapon_select_4')
  invalid += [valid.reject { |k, _| k == 'aim' }, valid.reject { |k, _| k == 'life' }, valid.reject { |k, _| %w[aim life].include?(k) },
    valid.merge('life' => 1), valid.merge('life' => -1), valid.merge('life' => '0'), valid.merge('g' => 0), valid.merge('r' => 'old'),
    valid.merge('aim' => [0, 360]), valid.merge('aim' => [1, '90']), valid.merge('seat' => 1), valid.merge('player' => 'Bob'),
    valid.merge('weapon' => 4)]
  before = c.weapon_state
  invalid.each do |bad|
    c.guest.send(:emit_event, bad)
    3.times { c.step }
    assert(c.weapon_state == before, "Malformed selection #{bad.inspect} mutated the host weapon")
  end
  c.h.clients['Watcher'].send(:emit_event, valid)
  3.times { c.step }
  c.h.native_bus.sessions['Alice'].deliver_event('Mallory', c.guest.send(:encode_packet, valid, kind: 'event', sequence: 90_000))
  3.times { c.step }
  assert(c.weapon_state == before && engine.weapon(0).id == 0, 'An observer or unauthenticated sender selected a weapon')
  c.press(c.tap(0x35))
  assert(engine.weapon(1).id == 4, 'A valid selection after rejected traffic was lost')
  engine.inventories[1].instance_variable_set(:@owned_mask, owned)
  puts 'PASS network current no-op, duplicates, schema/life/aim guards, non-original ID 12, observer and forged sender rejection'
ensure
  c.close
end

c = WeaponKeyNetworkCase.new
begin
  engine, bob = c.engine, c.engine.players[1]
  [0x32, 0x33, 0x34, 0x36, 0x37, 0x38, 0x39, 0xBD, 0xBB].each do |key|
    before, draws, sent = c.weapon_state, c.draws, c.reliable.length
    c.press(c.tap(key))
    assert(c.reliable.length == sent + 1, "Unowned key #{key} was not left to host authority")
    assert(c.weapon_state == before && c.draws == draws && engine.weapon(1).id == 0, "Unowned key #{key} mutated the host weapon")
  end
  c.press(c.tap(0x35))
  assert(engine.weapon(1).id == 4, 'Owned selection after unavailable requests was rejected')
  c.press(c.tap(0x30))
  assert(engine.weapon(1).id == 9, 'Knife selection fixture failed')
  c.session.drop = true
  c.press(c.tap(0x31), settle: 3)
  stale = c.session.reliable_sent.last.first
  assert(engine.weapon(1).id == 9, 'A dropped pre-death selection reached the host')
  alice = engine.players[0]
  alice.x, alice.y, alice.angle = 3.0, 2.0, 0.0
  bob.x, bob.y, bob.health = 3.0, 5.0, 7
  assert(engine.command(0, 'fire') && bob.health.zero?, 'Stale selection test did not create an actual death')
  c.step
  c.h.commit_kill
  430.times { c.step }
  assert(bob.health == 100 && c.guest.snapshot['p'][1][9] == 1 && engine.weapon(1).id == 4, 'Actual respawn fixture did not reach the next life')
  2.times { c.h.native_bus.sessions['Alice'].deliver_event('Bob', stale) }
  6.times { c.step }
  assert(engine.weapon(1).id == 4, 'A delayed pre-death selection changed the new life weapon')
  c.session.drop = false
  c.press(c.tap(0x31))
  fresh = c.reliable.last['d']
  assert(engine.weapon(1).id == 0 && fresh['life'] == 1 && fresh['command'] == 'weapon_select_0', 'Fresh-life selection failed or was not bound to the new life')
  puts 'PASS unavailable keys leave the host untouched; stale-life selection is rejected after an actual death and respawn'
ensure
  c.close
end

c = WeaponKeyNetworkCase.new(players: %w[Alice Bob Carol], viewers: %w[Alice Bob Carol])
begin
  engine, alice, bob, carol = c.engine, *c.engine.players
  alice.x, alice.y, alice.angle, alice.kills = 3.0, 2.0, 0.0, 9
  carol.x, carol.y, carol.health = 3.0, 5.0, 7
  assert(engine.command(0, 'fire') && carol.health.zero?, 'Pause test did not produce an actual unrelated winning kill')
  5.times { c.step }
  assert(c.host.paused && c.guest.paused, 'Pending score did not pause clients')
  c.guest.send(:emit_event, c.body('weapon_select_4'))
  3.times { c.step }
  rejected = c.session.reliable_sent.last.first
  assert(engine.weapon(1).id == 0, 'A reliable selection bypassed the pending-kill pause')
  sent = c.reliable.length
  c.press(c.tap(0x35), settle: 3)
  assert(c.reliable.length == sent, 'Paused local input queued a weapon selection')
  c.h.commit_kill
  5.times { c.step }
  c.h.native_bus.sessions['Alice'].deliver_event('Bob', rejected)
  3.times { c.step }
  assert(engine.weapon(1).id == 0, 'Resume replayed a pause-rejected selection')
  c.press(c.tap(0x35))
  assert(engine.weapon(1).id == 4, 'Fresh selection remained blocked after the pause')
  c.h.surfaces['Alice'].controls[:commands] = ['weapon_select_9']
  c.h.advance(1)
  assert(engine.weapon(0).id == 9 && c.host.instance_variable_get(:@event_sequence).zero?, 'Host-local selection failed or queued a network command')
  puts 'PASS pending-kill pause rejects without replay; host-local selection uses the Engine directly'
ensure
  c.close
end

if defined?(BinaryRulesLoad)
  %w[lib/deathmatch/client.rb lib/deathmatch/engine.rb lib/deathmatch/weapons.rb lib/game_surfaces/deathmatch_surface.rb].each do |path|
    assert(BinaryRulesLoad.instance_variable_get(:@loaded)[File.join(BinaryRulesLoad::ROOT, path)], "The binary test bypassed #{path}")
  end
  puts 'PASS weapon key network scenario used binary-loaded production sources'
end
