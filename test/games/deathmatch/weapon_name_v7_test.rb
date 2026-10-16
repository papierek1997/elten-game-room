require_relative '../../support/background_help_native'
require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'
module GameSurfaces; module ActionEmitter; end; end
require_relative '../../../lib/game_surfaces/deathmatch_surface'
GameRoomTestLocalization.use_language('en') if defined?(BinaryRulesLoad)

def assert(value, message)
  raise message unless value
end

class Audio3DEffect
  class << self
    attr_accessor :ready
    def load = ready
  end
end
Audio3DEffect.ready = true

class WeaponNameSpatialProbe < RadarSoundProbe
  def initialize(_position)
    super()
    @pan = 0.0
  end
  def spatial? = true
  def spatial_position=(_value); end
  def stop; @playing = false; end
  def finished? = !!@closed
end

class WeaponNameSpatialProgram < RadarProgramProbe
  def create_spatial_sound_from_asset(asset, position:, loop:)
    sound = WeaponNameSpatialProbe.new(position)
    @sounds << [asset, loop, sound]
    sound
  end
  private
  def deathmatch_hrtf? = true
  def save_deathmatch_hrtf(_value); end
end

NAMES = GameRoomDeathmatch::Weapons::DATA.map { |definition| "rtr_weapon_name_#{definition.audio_id}" }.freeze

def weapon_name_plays(program, asset = nil)
  program.sounds.select { |name, _, _| asset ? name == asset : name.start_with?('rtr_weapon_name_') }
    .sum { |_, _, sound| sound.plays }
end

def asset_plays(program, asset)
  program.sounds.select { |name, _, _| name == asset }.sum { |_, _, sound| sound.plays }
end

def finish_names(program)
  program.sounds.each { |name, _, sound| sound.pause if name.start_with?('rtr_weapon_name_') }
end

def pickup_offset(map, player)
  [1, -1].find { |offset| map.contains?(player.x + offset, player.y) && map.surface_at(player.x + offset, player.y) } ||
    raise('Fixture has no adjacent pickup cell')
end

def place(engine, map, seat, slot, weapon_id)
  player = engine.players[seat]
  dx = pickup_offset(map, player)
  engine.presents.slots[slot] = GameRoomDeathmatch::Presents::Item.new(player.x + dx, player.y, 2, weapon_id, true, 0.0)
  dx
end

def audio_snapshot(viewer_row = [4.0, 4.0, 0.0])
  {'p' => [[*viewer_row, 100, 50, 0, 0, 0, 0, 0, 0, 0, 0, 2, 529],
    [9.0, 4.0, 0.0, 100, 50, 0, 0, 0, 0, 0, 0, 0, 0, 2, 529]], 'fx' => []}
end

map = GameRoomDeathmatch::Maps.all.find { |entry| GameRoomDeathmatch::Presents.count(entry) >= 3 }
raise 'Fixture requires a map with at least three present slots' unless map
h = DeathmatchClientTest::Harness.new(players: %w[Alice Bob], viewers: %w[Alice Bob Watcher],
  options: {'map' => map.id}, engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
programs, spoken = {}, {}
begin
  $native_tutorial_driver = DeathmatchClientTest::KeyboardDriver.new(h)
  EltenAPI::KeyboardState.reset
  h.clients.each do |name, client|
    program = programs[name] = RadarProgramProbe.new
    audio = GameRoomDeathmatch::Audio.new(program, clock: -> { h.now })
    audio.map = map
    audio.load
    client.instance_variable_set(:@audio, audio)
    client.instance_variable_set(:@program, program)
    spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena',
      players: %w[Alice Bob], viewer: %w[Alice Bob].index(name), scores: [0, 0],
      deaths: [0, 0], finished: false, can_join: false)
    surface = h.surfaces[name] = GameSurfaces::DeathmatchSurface.new(spec)
    spoken[name] = []
    surface.define_singleton_method(:speak) { |text, **_options| spoken.fetch(name) << text }
    h.forms[name] = GameRoomUI::Form.new(surface.fields, quiet: true)
    client.attach_view(h.forms[name], surface)
  end
  h.advance(10)
  raise 'Fixture clients did not become ready' unless h.clients.values.none?(&:paused)
  assert(programs.values.all? { |program| weapon_name_plays(program).zero? },
    'Initial inventory played a weapon name')
  spoken.each_value do |messages|
    assert(messages.all? { |text| text == 'Experience is unavailable. You can play as Soldier.' },
      'Initial inventory spoke something other than the progression access notice')
    messages.clear
  end
  assert(h.clients.fetch('Watcher').send(:local_command, 'weapon_name', 7) == false &&
    weapon_name_plays(programs.fetch('Watcher')).zero?, 'An observer client accepted a weapon-name request')

  engine = h.clients.fetch('Alice').engine
  alice_program = programs.fetch('Alice')
  raise 'Fixture already owns MP-5' if engine.inventories.first.owned?(7)
  dx = place(engine, map, 0, 0, 7)
  h.advance(1)
  raise 'Real engine did not collect the MP-5' unless engine.inventories.first.owned?(7)
  assert(weapon_name_plays(alice_program, 'rtr_weapon_name_mp5') == 1 && weapon_name_plays(alice_program) == 1,
    'MP-5 pickup did not play its own name exactly once')
  voice = alice_program.sounds.find { |name, _, _| name == 'rtr_weapon_name_mp5' }
  assert(voice[1] == false && voice[2].pan == 0.0 && voice[2].volume == 1.0, 'MP-5 name is not a centred one-shot at full Game Room volume')
  assert(spoken.fetch('Alice').empty?, "MP-5 pickup still spoke: #{spoken.fetch('Alice').inspect}")
  fx = alice_program.sounds.select { |name, _, sound| name == 'rtr_present_weapon_take' && sound.plays > 0 }
  assert(fx.length == 1 && fx.first[2].pan * dx > 0, 'Pickup FX is no longer played once at the present position')
  h.advance(5)
  assert(weapon_name_plays(alice_program) == 1 && spoken.fetch('Alice').empty? &&
    asset_plays(alice_program, 'rtr_present_weapon_take') == 1, 'Repeated snapshots replayed the pickup')
  %w[Bob Watcher].each do |name|
    assert(weapon_name_plays(programs.fetch(name)).zero? && spoken.fetch(name).empty? &&
      asset_plays(programs.fetch(name), 'rtr_present_weapon_take') == 1,
      "#{name} heard another player's weapon name or lost the pickup FX")
  end
  puts 'PASS real host pickup: MP-5 name once, centred, no speech; FX kept at the present; no replay; no name for others'

  finish_names(alice_program)
  place(engine, map, 0, 0, 7)
  h.advance(1)
  assert(asset_plays(alice_program, 'rtr_present_weapon_take') == 2, 'Duplicate MP-5 present did not play its FX')
  assert(weapon_name_plays(alice_program) == 1 && spoken.fetch('Alice').empty?, 'Duplicate MP-5 ammunition played a name or spoke')
  place(engine, map, 0, 1, 8)
  place(engine, map, 0, 2, 1)
  h.advance(1)
  assert(engine.inventories.first.owned?(1) && engine.inventories.first.owned?(8), 'Engine did not collect two weapons at once')
  assert(weapon_name_plays(alice_program, 'rtr_weapon_name_m60') == 1 && weapon_name_plays(alice_program, 'rtr_weapon_name_ak47').zero?,
    'Two weapons in one frame did not start with the lower weapon ID only')
  h.advance(2)
  assert(weapon_name_plays(alice_program, 'rtr_weapon_name_ak47').zero?, 'Second weapon name overlapped the first')
  finish_names(alice_program)
  h.advance(1)
  assert(weapon_name_plays(alice_program, 'rtr_weapon_name_ak47') == 1 && weapon_name_plays(alice_program) == 3,
    'Queued second weapon name did not play after the first finished')
  h.advance(3)
  assert(weapon_name_plays(alice_program) == 3 && spoken.fetch('Alice').empty?, 'Queued names repeated or spoke')
  puts 'PASS duplicate ammunition is silent; two pickups in one frame play in turn without overlap or repeats'

  finish_names(alice_program)
  alice = engine.players[0]
  alice.health, alice.respawn_left, alice.deaths = 0, 0.05, alice.deaths + 1
  h.advance(4)
  raise 'Fixture player did not respawn' unless alice.health == 100 && !engine.inventories.first.owned?(7)
  assert(weapon_name_plays(alice_program) == 3 && spoken.fetch('Alice').none? { |text| text.include?('Weapon acquired') },
    'Death or respawn announced a weapon')
  place(engine, map, 0, 0, 7)
  h.advance(1)
  assert(weapon_name_plays(alice_program, 'rtr_weapon_name_mp5') == 2 && weapon_name_plays(alice_program) == 4,
    'MP-5 found again in a new life was not named once')
  assert(spoken.fetch('Alice').none? { |text| text.include?('Weapon acquired') }, 'Pickup after respawn spoke')
  puts 'PASS respawn: no name for the inventory reset; a new life names a newly found MP-5 once'

  bob_program = programs.fetch('Bob')
  before = programs.transform_values { |program| weapon_name_plays(program) }
  place(engine, map, 1, 1, 3)
  h.advance(3)
  raise 'Guest pickup was not collected by the host' unless engine.inventories[1].owned?(3)
  assert(weapon_name_plays(bob_program, 'rtr_weapon_name_mg4') == 1 && spoken.fetch('Bob').empty?,
    'Guest pickup did not play its own name once without speech')
  assert(weapon_name_plays(alice_program) == before.fetch('Alice') &&
    weapon_name_plays(programs.fetch('Watcher')) == before.fetch('Watcher'), "Bob's weapon name played for another viewer")
  puts 'PASS guest pickup over the realtime channel names the weapon only for the guest'

  alice_program.gain = 0.0
  spoken.fetch('Alice').clear
  before = weapon_name_plays(alice_program)
  place(engine, map, 0, 2, 2)
  h.advance(1)
  raise 'Fixture did not collect SOSS-90' unless engine.inventories.first.owned?(2)
  assert(spoken.fetch('Alice') == ['Weapon acquired: SOSS-90.'] && weapon_name_plays(alice_program) == before,
    "Muted game sounds did not fall back to pickup speech: #{spoken.fetch('Alice').inspect}")
  alice_program.gain = 1.0
  puts 'PASS muted Game Room sounds: the real client falls back to the old pickup speech'

  spoken.fetch('Alice').clear
  before = programs.transform_values { |program| weapon_name_plays(program) }
  engine.command(0, 'weapon_select_7')
  h.advance(3)
  assert(engine.snapshot['p'][0][12] == 7 && weapon_name_plays(alice_program) == before.fetch('Alice') + 1 &&
    spoken.fetch('Alice').empty?, 'Real host weapon switch did not play a name instead of ammunition speech')
  %w[Bob Watcher].each do |name|
    assert(weapon_name_plays(programs.fetch(name)) == before.fetch(name), "#{name} heard the host switch")
  end
  assert(h.clients.fetch('Watcher').send(:local_command, 'weapon_name_switch', 7) == false,
    'Observer client accepted a weapon switch announcement')
  before = programs.transform_values { |program| weapon_name_plays(program) }
  engine.command(1, 'weapon_select_3')
  h.advance(3)
  assert(weapon_name_plays(bob_program) == before.fetch('Bob') + 1 && spoken.fetch('Bob').empty?,
    'Guest switch over the realtime channel did not name only the guest weapon')
  %w[Alice Watcher].each do |name|
    assert(weapon_name_plays(programs.fetch(name)) == before.fetch(name), "#{name} heard the guest switch")
  end
  puts 'PASS real host and guest switches play their own names without speech; other players and observer remain silent'
ensure
  h.close
end
assert(programs.values.all? { |program| program.sounds.all? { |_, _, sound| sound.closed } }, 'Client close leaked audio handles')

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
assert(audio.announce_weapon(7) == false && program.sounds.empty?, 'Unloaded audio accepted a weapon name')
audio.load
NAMES.each_with_index do |asset, id|
  assert(audio.announce_weapon(id) == true, "Weapon #{id} has no playable name")
  created = program.sounds.select { |name, _, _| name == asset }
  assert(created.length == 1 && created.first[1] == false && created.first[2].plays == 1 && created.first[2].pan == 0.0,
    "Weapon #{id} did not play #{asset} once, centred and unlooped")
  finish_names(program)
end
assert(program.sounds.map(&:first).select { |name| name.start_with?('rtr_weapon_name_') } == NAMES,
  'Weapon IDs are not mapped to their own recordings in order')
[-1, 17, 18, nil, '7', 7.0].each do |id|
  assert(audio.announce_weapon(id) == false, "Invalid weapon ID was accepted: #{id.inspect}")
end
assert(program.sounds.length == NAMES.length, 'Invalid weapon IDs created sounds')
assert(audio.announce_weapon(7) && weapon_name_plays(program, 'rtr_weapon_name_mp5') == 2 &&
  program.sounds.count { |name, _, _| name == 'rtr_weapon_name_mp5' } == 1, 'Weapon-name voice is not reused')
finish_names(program)
audio.announce_weapon(7)
audio.announce_weapon(8)
audio.announce_weapon(8)
3.times do
  finish_names(program)
  audio.tick
end
assert(weapon_name_plays(program, 'rtr_weapon_name_ak47') == 2, 'A repeated request queued the same weapon name twice')
audio.close
assert(program.sounds.all? { |_, _, sound| sound.closed } && program.released.length == program.managed.length,
  'Audio close leaked weapon-name voices')
puts 'PASS all 17 weapon IDs map to their own recordings; invalid IDs rejected; voices reused and released'

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
audio.update(audio_snapshot, viewer: 0, paused: false)
audio.announce_weapon(7)
audio.announce_weapon(8)
audio.update(audio_snapshot, viewer: 1, paused: false)
finish_names(program)
audio.tick
assert(weapon_name_plays(program, 'rtr_weapon_name_ak47').zero?, 'A queued name survived a viewer switch')
mp5 = program.sounds.find { |name, _, _| name == 'rtr_weapon_name_mp5' }.last
audio.announce_weapon(7)
assert(mp5.playing?, 'Name did not restart for the new viewer')
audio.silence
assert(!mp5.playing?, 'Silence did not stop a weapon name')
audio.announce_weapon(7)
audio.announce_weapon(8)
audio.reset
finish_names(program)
audio.tick
assert(weapon_name_plays(program, 'rtr_weapon_name_ak47').zero?, 'Reset kept a queued weapon name')
audio.announce_weapon(7)
audio.update(audio_snapshot, viewer: 1, paused: true)
assert(!mp5.playing?, 'Paused stream kept a weapon name playing')
audio.close
puts 'PASS viewer switch, silence, reset and pause stop current and queued weapon names'

program = RadarProgramProbe.new
program.gain = 0.0
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
assert(audio.announce_weapon(7) == false && program.sounds.none? { |name, _, _| name.start_with?('rtr_weapon_name_') },
  'Muted Game Room sound still created a weapon name')
program.gain = 0.5
assert(audio.announce_weapon(7) == true, 'Weapon name refused a reduced Game Room volume')
voice = program.sounds.find { |name, _, _| name == 'rtr_weapon_name_mp5' }.last
assert(voice.volume == 0.5 && voice.pan == 0.0, 'Weapon name ignores the Game Room sound volume')
audio.announce_weapon(8)
program.gain = 0.2
audio.tick
assert(voice.playing? && voice.volume == 0.2, 'F2 did not lower a weapon name that is already playing')
program.gain = 0.0
audio.tick
assert(voice.volume == 0.0, 'Muting Game Room sounds left a playing weapon name audible')
program.gain = 0.7
audio.tick
assert(voice.volume == 0.7, 'F3 did not raise a weapon name that is already playing')
program.gain = 0.4
finish_names(program)
audio.tick
ak47 = program.sounds.find { |name, _, _| name == 'rtr_weapon_name_ak47' }.last
assert(ak47.playing? && ak47.volume == 0.4 && voice.volume == 0.7, 'The next queued weapon name did not use the current volume')
program.gain = 0.6
audio.tick
assert(ak47.volume == 0.6 && voice.volume == 0.7, 'A live volume change reached a finished weapon name instead of the current one')
program.enabled = false
finish_names(program)
assert(audio.announce_weapon(8) == false, 'Disabled Game Room sounds still accepted a weapon name')
audio.close
missing = RadarProgramProbe.new
missing.define_singleton_method(:create_sound_from_asset) do |asset, loop:|
  asset == 'rtr_weapon_name_mp5' ? nil : super(asset, loop: loop)
end
audio = GameRoomDeathmatch::Audio.new(missing)
audio.load
assert(audio.announce_weapon(7) == false && audio.announce_weapon(8) == true, 'A missing recording was reported as played')
finish_names(missing)
audio.tick
assert(audio.announce_weapon(7) == false, 'A missing recording blocked later requests incorrectly')
audio.close
puts 'PASS Game Room sound settings: volume applied, muted, disabled or missing recording refuses playback'

program = WeaponNameSpatialProgram.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.load
assert(audio.hrtf?, 'HRTF fixture is not active')
audio.update(audio_snapshot, viewer: 0, paused: false)
audio.announce_weapon(7)
voice = program.sounds.find { |name, _, _| name == 'rtr_weapon_name_mp5' }
assert(voice && !voice.last.is_a?(WeaponNameSpatialProbe) && voice.last.pan == 0.0 && voice.last.plays == 1,
  'Weapon name became an HRTF voice')
assert(audio.toggle_hrtf == :off && audio.toggle_hrtf == :on, 'HRTF toggle fixture failed')
assert(voice.last.closed, 'HRTF rebuild leaked the weapon-name voice')
audio.announce_weapon(7)
rebuilt = program.sounds.reverse.find { |name, _, _| name == 'rtr_weapon_name_mp5' }.last
assert(!rebuilt.equal?(voice.last) && !rebuilt.is_a?(WeaponNameSpatialProbe) && rebuilt.plays == 1,
  'Weapon name after an HRTF toggle is not a fresh centred voice')
audio.announce_weapon(8)
audio.toggle_hrtf
finish_names(program)
audio.tick
assert(program.sounds.select { |name, _, _| name == 'rtr_weapon_name_ak47' }.all? { |_, _, sound| sound.plays.zero? && sound.closed },
  'A name queued before an HRTF rebuild played or leaked afterwards')
audio.announce_weapon(7)
audio.announce_weapon(8)
audio.close
audio.tick
assert(audio.announce_weapon(7) == false, 'Closed audio accepted a weapon name')
assert(program.sounds.all? { |_, _, sound| sound.closed } && weapon_name_plays(program, 'rtr_weapon_name_ak47').zero?,
  'Close left a queued weapon name or an open voice')
puts 'PASS HRTF on: weapon names stay centred stereo voices, also after toggling 3D sound'

engine = GameRoomDeathmatch::Engine.new(player_count: 2)
spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
  viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
build = lambda do |result|
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  calls, texts = [], []
  surface.on_deathmatch_command = ->(command, *args) { calls << [command, *args]; result } unless result == :none
  surface.define_singleton_method(:speak) { |text| texts << text }
  [surface, calls, texts]
end
gain = lambda do |state, seat, *ids|
  next_state = Marshal.load(Marshal.dump(state))
  ids.each { |id| next_state['p'][seat][14] |= 1 << id }
  next_state
end
base = engine.snapshot
surface, calls, texts = build.call(true)
surface.present(base, '')
surface.present(gain.call(base, 0, 7), '')
assert(calls == [['weapon_name', 7]] && texts.empty?, "Played weapon name did not replace speech: #{calls.inspect} #{texts.inspect}")
selected = gain.call(base, 0, 7, 8)
selected['p'][0][12], selected['p'][0][4], selected['p'][0][13] = 8, 67, 2
surface.present(selected, '')
assert(calls.last(2) == [['weapon_name_switch', 8], ['weapon_name', 8]] && texts.empty?,
  "Switch must interrupt first, then queue the same-frame pickup without speech: #{calls.inspect} #{texts.inspect}")
surface, calls, texts = build.call(false)
surface.present(base, '')
surface.present(gain.call(base, 0, 7, 8), '')
assert(calls == [['weapon_name', 7], ['weapon_name', 8]] && texts == ['Weapon acquired: MP-5. Weapon acquired: AK-47.'],
  "Unavailable recording did not fall back to speech: #{texts.inspect}")
surface, _calls, texts = build.call(:none)
surface.present(base, '')
surface.present(gain.call(base, 0, 7), '')
assert(texts == ['Weapon acquired: MP-5.'], 'Surface without a client lost the pickup speech')
surface, calls, texts = build.call(true)
surface.present(base, '')
surface.present(gain.call(base, 1, 7), '')
surface.present(gain.call(base, 0, 7), 'Waiting for the host.')
assert(calls.empty? && texts.empty?, 'Another player or a paused status requested a weapon name')
observer = spec.dup
observer.viewer = nil
surface = GameSurfaces::DeathmatchSurface.new(observer)
calls = []
surface.on_deathmatch_command = ->(command, *args) { calls << [command, *args]; true }
surface.present(base, '')
surface.present(gain.call(base, 0, 7), '')
assert(calls.empty?, 'Observer surface requested a weapon name')
surface, calls, texts = build.call(true)
surface.present(base, '')
surface.handle_command('ammo')
assert(calls.empty? && texts == ['50 ammunition, 4 magazines.'], 'Explicit ammunition request included the name or triggered audio')
puts 'PASS surface: pickup and switch use recordings, X uses speech; fallback and viewer/status guards retained'

def switch_fixture(program = RadarProgramProbe.new, viewer: 0)
  state = GameRoomDeathmatch::Engine.new(player_count: 2).snapshot
  state['p'][0][14] |= (1 << 1) | (1 << 7) | (1 << 8)
  audio = GameRoomDeathmatch::Audio.new(program)
  audio.load
  audio.update(state, viewer: viewer, paused: false)
  client = GameRoomDeathmatch::Client.allocate
  client.instance_variable_set(:@side, viewer)
  client.instance_variable_set(:@audio, audio)
  spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
    viewer: viewer, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  texts = []
  surface.define_singleton_method(:speak) { |text| texts << text }
  surface.on_deathmatch_command = client.method(:local_command)
  surface.present(state, '')
  [surface, audio, program, texts, state]
end

def selected_state(state, id)
  selected = Marshal.load(Marshal.dump(state))
  weapon = GameRoomDeathmatch::Weapons.fetch(id)
  selected['p'][0][12], selected['p'][0][4], selected['p'][0][13] = id, weapon.initial_ammo, weapon.initial_clips
  selected
end

surface, audio, program, texts, state = switch_fixture
begin
  audio.announce_weapon(7)
  audio.announce_weapon(8)
  surface.present(selected_state(state, 1), '')
  mp5 = program.sounds.find { |asset, _, _| asset == 'rtr_weapon_name_mp5' }.last
  m60 = program.sounds.find { |asset, _, _| asset == 'rtr_weapon_name_m60' }.last
  assert(!mp5.playing? && m60.playing? && m60.pan == 0.0 && m60.volume == 1.0 && texts.empty?,
    'Switch did not interrupt the playing pickup with a centred own voice without speech')
  assert(weapon_name_plays(program, 'rtr_weapon_name_ak47').zero?, 'Switch allowed an old queued pickup to play')
  [0, 7, 8, 1].each { |id| surface.present(selected_state(state, id), '') }
  playing = program.sounds.select { |asset, _, sound| asset.start_with?('rtr_weapon_name_') && sound.playing? }
  assert(playing.map(&:first) == ['rtr_weapon_name_m60'] && texts.empty?, 'Rapid switches overlapped or spoke')
  before = weapon_name_plays(program)
  5.times { finish_names(program); audio.tick }
  assert(weapon_name_plays(program) == before, 'Rapid switches left a name backlog')
  puts 'PASS switch interrupts current and queued pickup names; rapid switches leave only the latest centred name'
ensure
  audio.close
end

surface, audio, program, texts, state = switch_fixture
begin
  together = selected_state(gain.call(state, 0, 2, 3), 2)
  surface.present(together, '')
  assert(weapon_name_plays(program, 'rtr_weapon_name_soss90') == 1 && weapon_name_plays(program) == 1,
    'Same-frame switch must start before pickup names')
  finish_names(program)
  audio.tick
  assert(weapon_name_plays(program, 'rtr_weapon_name_soss90') == 2 && weapon_name_plays(program) == 2,
    'Same-frame pickup of the selected weapon was lost instead of queued after its switch')
  finish_names(program)
  audio.tick
  assert(weapon_name_plays(program, 'rtr_weapon_name_mg4') == 1 && weapon_name_plays(program) == 3 && texts.empty?,
    'Same-frame pickups did not follow the switch in weapon-ID order without speech')
  surface.present(together, '')
  finish_names(program)
  audio.tick
  assert(weapon_name_plays(program) == 3, 'Repeated combined snapshot replayed a switch or pickup')
  puts 'PASS same-frame ordering: switch first, then each pickup in weapon-ID order, including the selected weapon'
ensure
  audio.close
end

[:muted, :disabled, :missing].each do |mode|
  program = RadarProgramProbe.new
  if mode == :missing
    program.define_singleton_method(:create_sound_from_asset) do |asset, loop:|
      asset == 'rtr_weapon_name_ak47' ? nil : super(asset, loop: loop)
    end
  end
  surface, audio, program, texts, state = switch_fixture(program)
  begin
    audio.announce_weapon(7)
    audio.announce_weapon(1)
    program.gain = 0.0 if mode == :muted
    program.enabled = false if mode == :disabled
    surface.present(selected_state(state, 8), '')
    assert(texts == ['AK-47. 90 ammunition, 2 clips.'], "#{mode} switch did not fall back to the new X text: #{texts.inspect}")
    assert(program.sounds.none? { |asset, _, sound| asset.start_with?('rtr_weapon_name_') && sound.playing? },
      "#{mode} switch left an old name playing over speech")
    program.gain, program.enabled = 1.0, true
    before = weapon_name_plays(program)
    audio.tick
    assert(weapon_name_plays(program) == before, "#{mode} switch retained an old queued name")
  ensure
    audio.close
  end
end
puts 'PASS muted, disabled and missing switch samples stop old names and fall back to ammunition speech'

surface, audio, program, texts, state = switch_fixture(viewer: nil)
begin
  surface.present(selected_state(state, 8), '')
  assert(texts.empty? && weapon_name_plays(program).zero?, 'Observer surface announced a weapon switch')
ensure
  audio.close
end
[:life, :viewer, :roster, :dead, :paused, :respawn].each do |change|
  surface, calls, texts = build.call(true)
  surface.present(base, '')
  selected = selected_state(base, 9)
  selected['p'][0][9] += 1 if change == :life
  selected['p'][0][3] = 0 if change == :dead
  if change == :respawn
    dead = Marshal.load(Marshal.dump(base))
    dead['p'][0][3] = 0
    surface.present(dead, '')
  end
  replacement = spec.dup
  replacement.viewer = 1 if change == :viewer
  replacement.players = %w[Carol Bob] if change == :roster
  selected['p'][1][12] = 9 if change == :viewer
  surface.update_spec(replacement)
  surface.present(selected, change == :paused ? 'Waiting for the host.' : '')
  assert(calls.empty? && texts.empty?, "#{change} boundary replayed a weapon switch")
end
[false, :none].each do |result|
  surface, calls, texts = build.call(result)
  surface.present(base, '')
  surface.present(selected_state(base, 9), '')
  assert(texts == ['Knife. No ammunition required.'], 'Unavailable client did not preserve melee switch speech')
end
puts 'PASS switch observer, life, viewer, roster, dead and paused guards; absent/refusing client uses melee speech'
