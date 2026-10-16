require_relative '../../support/background_help_native'
require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/weapons'
module GameSurfaces; module ActionEmitter; end; end
require_relative '../../../lib/game_surfaces/deathmatch_surface'
GameRoomTestLocalization.use_language('en') if defined?(BinaryRulesLoad)

clock = Struct.new(:now).new(0.0)
driver = DeathmatchClientTest::KeyboardDriver.new(clock)
$native_tutorial_driver = driver
EltenAPI::KeyboardState.reset
spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
  viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
surface = GameSurfaces::DeathmatchSurface.new(spec)
expected_tips = ['K: attack with the selected weapon.', 'Left Ctrl: attack with the selected weapon.',
  'Right Ctrl: attack with the selected weapon.', 'Left mouse button: attack with the selected weapon.', 'R: reload the selected firearm.']
assert((expected_tips - surface.fields.first.instance_variable_get(:@customtips)).empty?, 'Arena help still describes every selected weapon as a rifle')
form = GameRoomUI::Form.new(surface.fields, quiet: true)
form.focus
step = ->(events = [], held = []) { driver.frame(form, events, held: held); surface.input(form) }
tap = ->(key, modifiers = []) do
  modifiers.map { |code| [code, true, driver.state([code])] } +
    [[key, true, driver.state(modifiers + [key])], [key, false]] + modifiers.reverse.map { |code| [code, false] }
end
[[0xDB, 'weapon_previous'], [0xDD, 'weapon_next']].each do |key, command|
  step.call
  assert(step.call(tap.call(key))[:commands] == [command], 'A quick native bracket tap did not select one weapon')
  assert(surface.input(form)[:commands].empty?, 'A bracket tap was consumed twice')
  step.call
  assert(step.call([[key, true, driver.state([key])]], [key])[:commands] == [command], 'Held bracket missed its first selection')
  assert(step.call([], [key])[:commands].empty?, 'Held bracket repeated weapon selection')
  surface.clear_input
  assert(step.call([], [key])[:commands].empty?, 'Focus recovery reused a held selection key')
  step.call([[key, false]])
  [0x10, 0x11, 0x12, 0x5B].each do |modifier|
    input = step.call(tap.call(key, [modifier]))
    assert(input[:commands].empty? && !input[:fire], 'A released modified bracket chord selected a weapon or fired')
    step.call
  end
end
puts 'PASS native bracket selection, tap/hold/focus guards and modifier isolation'

spoken = []
surface.define_singleton_method(:speak) { |text| spoken << text }
row = [2, 2, 0, 150, 50, 0, 0, 0, 0, 0, 0, 0, 0, 2, 529]
state = {'p' => [row.dup, row.dup], 'fx' => [], 'k' => 0}
surface.present(state, '')
assert(spoken.empty?, 'Initial inventory replay announced starting weapons')
surface.handle_command('health')
assert(spoken.last == '150 health.', 'Health presentation truncated a health pickup')
surface.handle_command('ammo')
assert(spoken.last == '50 ammunition, 2 magazines.', 'Ammo did not read ammunition and magazines without the weapon name')
spoken.clear
next_state = Marshal.load(Marshal.dump(state))
next_state['p'][1][14] |= 1 << 1
surface.present(next_state, '')
assert(spoken.empty?, 'Remote inventory pickup was spoken as our pickup')
next_state['p'][0][14] |= 1 << 1
surface.present(next_state, '')
assert(spoken == ['Weapon acquired: M-60.'], 'Own inventory gain was not announced once')
surface.present(next_state, '')
assert(spoken.length == 1, 'Repeated snapshot replayed a weapon pickup')
next_state['p'][0][12], next_state['p'][0][4], next_state['p'][0][13] = 1, 60, 2
surface.present(next_state, '')
assert(spoken.last == 'M-60. 60 ammunition, 2 clips.', 'Selected weapon change was not spoken')
next_state['p'][0][12], next_state['p'][0][4], next_state['p'][0][13] = 4, -1, -1
surface.present(next_state, '')
assert(spoken.last == 'Fists. No ammunition required.', 'Melee presentation read negative ammunition')
surface.handle_command('ammo')
assert(spoken.last == 'No ammunition required.', 'Melee ammo shortcut included the name or sentinel')
spoken.clear
surface.present(nil, 'Waiting')
surface.present(next_state, '')
assert(spoken.empty?, 'Reconnect baseline replayed inventory announcements')
legacy = {'p' => state['p'].map { |p| p.first(10) }, 'fx' => [], 'k' => 0}
surface.present(legacy, '')
surface.handle_command('ammo')
assert(spoken.last == 'Ammunition: 50.', 'Legacy ten-field ammo message changed')
legacy['p'].each { |p| p.concat([0, 0]) }
surface.present(legacy, '')
surface.handle_command('ammo')
assert(spoken.last == 'Ammunition: 50.', 'Legacy twelve-field ammo message changed')
puts 'PASS current weapon/ammo/clips, own-only pickup/change speech, melee and replay/legacy guards'

if defined?(BinaryRulesLoad)
  GameRoomTestLocalization.use_language('pl')
  localized = GameSurfaces::DeathmatchSurface.new(spec)
  localized.define_singleton_method(:speak) { |text| spoken << text }
  localized.present(state, '')
  localized.handle_command('health')
  assert(spoken.last == '150 zdrowia.', 'Packaged Polish health pickup speech is wrong')
  localized.handle_command('ammo')
  assert(spoken.last == 'Amunicja 50, 2 magazynki.', 'Packaged Polish ammunition readout is wrong')
  localized.handle_command('weapon')
  assert(spoken.last == 'MK-14', 'Packaged Polish weapon-name readout is wrong')
  localized.present(next_state, '')
  localized.handle_command('ammo')
  assert(spoken.last == 'Bez amunicji.', 'Packaged Polish melee ammunition readout is wrong')
  localized.handle_command('weapon')
  assert(spoken.last == "Pi\u0119\u015bci", 'Packaged Polish melee name readout is wrong')
  GameRoomTestLocalization.use_language('en')
  puts 'PASS actual packaged Polish health, weapon clips and melee speech'
end

module DeathmatchWeaponSurfaceTest
  class Engine < DeathmatchClientTest::Engine
    attr_accessor :selected
    def initialize(**args); super; @selected = 3; end
    def snapshot
      state = super
      weapon = GameRoomDeathmatch::Weapons.fetch(@selected)
      state['p'].map! do |source|
        row = source.first(10) + [0, 0, @selected, weapon.initial_clips, 8191]
        row[4] = weapon.initial_ammo
        row
      end
      state
    end
    def aim(_seat, _degrees); true; end
  end
end
h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob],
  engine_factory: ->(**args) { DeathmatchWeaponSurfaceTest::Engine.new(**args) })
begin
  h.advance(5)
  host, guest = h.clients.values_at('Alice', 'Bob')
  events = -> { h.channels['Bob'].event_sent.map { |data| JSON.parse(data) } }
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(20, seconds: 0.025)
  shots = events.call.select { |packet| packet.dig('d', 'command') == 'fire' }
  assert(shots.length == 1, 'Held automatic fire flooded the reliable channel')
  assert(host.engine.steps.count { |_dt, inputs| inputs.dig(1, :fire) } >= 9,
    'One trigger edge did not sustain automatic fire on the host')
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(3)
  [2, 5, 6, 4, 9].each do |id|
    host.engine.selected = id
    h.advance(3)
    baseline = events.call.length
    h.surfaces['Bob'].controls[:fire] = true
    h.advance(35)
    commands = events.call.drop(baseline).map { |packet| packet.dig('d', 'command') }
    assert(commands == ['fire'], "Held nonautomatic weapon #{id} spammed reliable shots")
    h.surfaces['Bob'].controls[:fire] = false
    h.advance(3)
    release = events.call.last['d']
    assert(release['command'] == 'fire_release' && release['aim'] == [0, 0.0] && release['life'] == 0, 'Release was not reliable and life-bound')
    assert(host.engine.commands.last == [1, 'fire_release'], 'Host did not apply nonautomatic release')
  end
  h.surfaces['Bob'].controls[:commands] = ['weapon_previous', 'weapon_next']
  h.advance(3)
  assert(host.engine.commands.last(2) == [[1, 'weapon_previous'], [1, 'weapon_next']], 'Reliable selection commands did not reach the host')
  events.call.last(2).each { |packet| assert(packet['d']['aim'] == [0, 0.0] && packet['d']['life'] == 0, 'Weapon selection omitted mandatory life/aim') }
  puts 'PASS selected automatic cadence, one nonautomatic press/release and reliable life-bound selection'

  template = events.call.last['d']
  %w[weapon_next weapon_previous fire_release].each do |command|
    body = template.merge('command' => command)
    invalid = [body.reject { |key, _| key == 'aim' }, body.reject { |key, _| key == 'life' },
      body.reject { |key, _| %w[aim life].include?(key) }, body.merge('life' => 1), body.merge('life' => -1),
      body.merge('g' => 0), body.merge('r' => 'old'), body.merge('aim' => [1, 360]), body.merge('aim' => [1, '90']),
      body.merge('seat' => 0), body.merge('player' => 'Alice')]
    before = host.engine.commands.length
    invalid.each { |bad| h.inject('Alice', 'Bob', bad, sequence: 50_000); host.frame }
    h.inject('Alice', 'Mallory', body, sequence: 50_000)
    host.frame
    assert(host.engine.commands.length == before, 'Invalid weapon command bypassed authentication, life or aim guards')
  end
  h.surfaces['Bob'].controls[:commands] = ['weapon_next']
  h.advance(3)
  assert(host.engine.commands.last == [1, 'weapon_next'], 'Invalid weapon traffic poisoned reliable sequencing')
  duplicate = events.call.last
  before = host.engine.commands.length
  h.inject('Alice', 'Bob', duplicate['d'], sequence: duplicate['n'])
  host.frame
  assert(host.engine.commands.length == before, 'Duplicate reliable weapon selection was applied twice')
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(3)
  host.instance_variable_set(:@control_ready, false)
  h.surfaces['Bob'].active = false
  h.advance(3)
  assert(host.engine.commands.last == [1, 'fire_release'], 'Focus loss failed to cancel a held attack while the host was paused')
  host.instance_variable_set(:@control_ready, true)
  h.surfaces['Bob'].active = true
  h.advance(5)
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(3)
  h.channels['Bob'].drop = true
  h.advance(12)
  assert(host.engine.commands.last == [1, 'fire_release'], 'Loss of guest heartbeats retained an armed melee attack')
  puts 'PASS authenticated life-bound weapon commands, replay guards, paused focus release and missing-heartbeat cancellation'
ensure
  h.close
end

h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(50)
  host, guest = h.clients.values_at('Alice', 'Bob')
  engine = host.engine
  alice, bob = engine.players
  alice.x, alice.y, alice.health, alice.shield_left = 3, 5, 500, 0
  bob.x, bob.y, bob.angle, bob.shield_left = 3, 2, 0, 0
  engine.inventories[1].pickup(2)
  h.surfaces['Bob'].controls[:commands] = ['weapon_next']
  h.advance(4)
  assert(engine.weapon(1).id == 2 && guest.snapshot['p'][1][12] == 2, 'Real engine did not switch guest to the acquired SOSS-90')
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(35)
  assert(bob.ammo == 4 && alice.health == 480, 'Real semi-automatic held press fired more than once')
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(3)
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(3)
  assert(bob.ammo == 3 && alice.health == 460, 'Real semi-automatic release failed to rearm')
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(4)
  h.surfaces['Bob'].controls[:commands] = ['weapon_next']
  h.advance(4)
  assert(engine.weapon(1).id == 4 && guest.snapshot['p'][1][4] == -1, 'Real melee selection or sentinel transport failed')
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(1, seconds: 0.02)
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(12, seconds: 0.02)
  assert(alice.health == 460, 'Reliable short melee press hit after its release canceled windup')
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(20, seconds: 0.02)
  assert(alice.health == 420, 'Held melee failed its windup or repeated without release')
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(4)
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(1, seconds: 0.02)
  h.surfaces['Bob'].active = false
  h.advance(15, seconds: 0.02)
  assert(alice.health == 420, 'Focus loss let a queued melee attack complete')
  puts 'PASS actual Engine selection, semi-automatic rearm, canceled short melee, one held impact and focus cancellation'
ensure
  h.close
end

h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob],
  engine_factory: ->(**args) { DeathmatchWeaponSurfaceTest::Engine.new(**args) })
begin
  h.advance(5)
  own_spec = spec.dup
  own_spec.viewer = 1
  own_surface = GameSurfaces::DeathmatchSurface.new(own_spec)
  own_surface.define_singleton_method(:input_active?) { |_form| false }
  speech = []
  own_surface.define_singleton_method(:speak) { |text, **_options| speech << text }
  guest = h.clients['Bob']
  own_form = GameRoomUI::Form.new(own_surface.fields, quiet: true)
  guest.attach_view(own_form, own_surface)
  h.channels['Bob'].connected = false
  h.advance(3)
  assert(speech.all? { |text| text == 'Experience is unavailable. You can play as Soldier.' },
    'Startup spoke something other than the progression access notice')
  speech.clear
  h.clients['Alice'].engine.selected = 4
  h.channels['Bob'].connected = true
  h.advance(4)
  assert(guest.snapshot['p'][1][12] == 4 && speech.empty?, 'Connection recovery replayed an old weapon change as a fresh announcement')
  h.clients['Alice'].engine.selected = 9
  h.advance(3)
  assert(speech == ['Knife. No ammunition required.'], 'A genuinely fresh selection after recovery stayed silent')
  puts 'PASS actual Client/Surface recovery establishes a silent inventory baseline before fresh announcements'
ensure
  h.close
end
