require_relative '../../support/deathmatch_settings'

class Program
  def self.server_app(**options); @server_app_uuid = options.fetch(:uuid); end
  def self.server_app_uuid; @server_app_uuid; end
  def self.app_runtime; nil; end
end
require_relative '../../../__app'
require_relative '../../../lib/deathmatch/client'
require_relative '../../../lib/deathmatch/spatial_audio'

class DeathmatchSettingsProgram < EltenGameRoom
  attr_reader :writes
  attr_accessor :fail_save
  def initialize; @stored, @writes = {}, 0; end
  def read_json(*_args, **_options); Marshal.load(Marshal.dump(@stored)); end
  def update_json(*_args, **_options)
    raise IOError, 'disk unavailable' if @fail_save
    @stored = yield(Marshal.load(Marshal.dump(@stored)))
    @writes += 1
  end
end

def driver
  EltenAPI::KeyboardState.reset
  $native_tutorial_driver = DeathmatchSettingsDriver.new
end

def sound_keys(driver, save: true)
  driver.key(0x28).key(0x09) do |form|
    assert(form.fields.first.options == ['General', 'Sound', 'Key configuration', 'Character voices', 'Advanced options'], 'Category order differs')
    assert(form.instance_variable_get(:@hidden)[5] && !form.instance_variable_get(:@hidden)[1], 'Sound visibility differs')
  end
  driver.key(0x20) { |form| assert(form.index == 1, 'Tab did not reach HRTF') }
  driver.key(0x09).key(0x09).key(0x09).key(0x20).key(0x09)
  driver.key(save ? 0x0D : 0x1B) { |form| assert(form.fields[form.index].label == 'Save', 'Sound Tab did not reach Save') }
end

program = DeathmatchSettingsProgram.new
assert(program.send(:deathmatch_hrtf?) && program.send(:deathmatch_preferences)['weapon_name_voice'] == 'samples', 'Fresh defaults changed')
input = driver
input.key(0x09) { |form| assert(form.instance_variable_get(:@hidden)[1..16].all? && form.fields[17].header == 'Aim assist' && form.fields[17].index == 0, 'General does not show the full aim assist default') }
input.key(0x1B) { |form| assert(form.index == 17, 'Tab in General did not reach aim assist') }
program.send(:show_deathmatch_settings)
input.finish
assert(program.writes == 0, 'Escape saved settings')
assist_program = DeathmatchSettingsProgram.new
input = driver
input.key(0x09).key(0x23).key(0x09).key(0x09)
input.key(0x0D) { |form| assert(form.fields[form.index].label == 'Save' && form.fields[17].index == 2, 'End did not select Off before Save') }
assist_program.send(:show_deathmatch_settings)
input.finish
assert(assist_program.send(:deathmatch_preferences)['aim_assist'] == false && assist_program.writes == 1, 'Unchecking aim assist was not saved')
input = driver
sound_keys(input, save: false)
program.send(:show_deathmatch_settings)
input.finish
assert(program.send(:deathmatch_hrtf?) && program.writes == 0, 'Cancel changed HRTF')
input = driver
sound_keys(input)
program.send(:show_deathmatch_settings)
input.finish
assert(!program.send(:deathmatch_hrtf?) && program.send(:deathmatch_preferences)['weapon_name_voice'] == 'speech', 'Sound settings did not save')
assert(program.writes == 1, 'Sound settings are not written atomically')
program.send(:save_deathmatch_hrtf, true)
assert(program.send(:deathmatch_hrtf?) && program.send(:deathmatch_preferences)['weapon_name_voice'] == 'speech', 'Shift+H overwrote preferences')
puts 'PASS native categories, visibility, Tab navigation, Save, Escape, atomic persistence and shared HRTF'

input = driver
input.key(0x28).key(0x28).key(0x09)
input.key(0x0D) do |form|
  labels = form.fields[5].options
  assert(labels.length == 30 && labels[4] == 'Turn left: J, Left arrow', 'Action labels are incomplete')
  assert(labels[8] == 'Turn to the previous cardinal direction (anticlockwise): Q', 'Q label is not absolute')
  assert(labels[9] == 'Turn to the next cardinal direction (clockwise): E', 'E label is not absolute')
  assert(labels[10] == 'Turn around by 180 degrees: ,' && labels[27] == 'Select MJ420 (Soldier): =' && labels.last.start_with?('Dodge right (Partisan):'), 'Weapon names or order changed')
end
input.key(0x2E) { |form| assert(form.fields.first.options == ['W', 'Up arrow'], 'Key list differs') }
input.key(0x1B) { |form| assert(form.fields.first.text.include?('Remove key W from Move forward?'), 'Delete confirmation differs') }
input.key(0x2E) { |form| assert(form.fields.first.options.first == 'W', 'Declining delete removed a key') }
input.key(0x09).key(0x0D)
input.key(0x09) { |form| assert(form.fields.first.options == ['Up arrow'], 'Confirmed deletion failed') }
input.key(0x0D).key(0x54).key(0x59).key(0x0D)
input.key(nil) { |form| assert(form.fields.first.options == ['Up arrow', 'T'], 'Captured T was not added') }
input.key(0x09).key(0x0D).key(0x54).key(0x0D)
input.key(nil) { |form| assert(form.fields.first.options == ['Up arrow', 'T'], 'Duplicate T was added') }
input.key(0x09).key(0x0D).key(0x51).key(0x0D)
input.key(0x1B) do |form|
  assert(form.fields.first.text.include?('Key Q is already assigned to: Turn to the previous cardinal direction (anticlockwise). Overwrite?'), 'Collision omitted owner')
end
input.key(0x09).key(0x0D).key(0x51).key(0x0D).key(0x09).key(0x0D)
input.key(nil) { |form| assert(form.fields.first.options == ['Up arrow', 'T', 'Q'], 'Overwrite did not move Q') }
input.key(0x09).key(0x0D).key(0x48).key(0x0D)
input.key(nil) do |form|
  assert(form.fields.first.options == ['Up arrow', 'T', 'Q'], 'Reserved H was assigned')
  assert(SpeechOutput.calls.any? { |call| call.first.include?('Key H is reserved: Read health') }, 'Reserved refusal omitted function')
end
input.key(0x09).key(0x0D).key(0x09).key(0x0D)
input.key(nil) { |form| assert(form.fields.first.options == ['Up arrow', 'T', 'Q'], 'Reserved Tab was assigned') }
input.key(0x09).key(0x0D).key([0x11, 0xA2, 0x50]).key(0x0D)
input.key(nil) do |form|
  assert(form.fields.first.options == ['Up arrow', 'T', 'Q'], 'Ctrl+P was captured as a plain P')
  assert(SpeechOutput.calls.any? { |call| call.first == 'Reserved shortcut Ctrl+P: Deathmatch settings.' }, 'Reserved chord omitted its table function')
end
input.key(0x09).key(0x0D).key(0x59).key(0x1B).key(0x1B)
input.key(0x09).key(0x09).key(0x0D)
program.send(:show_deathmatch_settings)
input.finish
keys = program.send(:deathmatch_preferences).fetch('keys')
assert(keys['forward'] == [0x26, 0x54, 0x51] && keys['quarter_left'].empty?, 'Edited keys did not persist')
puts 'PASS native key lists, Delete yes/no, capture Enter/Escape, duplicate, collision yes/no and reserved keys'

input = driver
input.key(0x28).key(0x28).key(0x09).key(0x09).key(0x0D).key(0x1B)
input.key(0x09).key(0x0D).key(0x09).key(0x0D).key(0x09).key(0x09).key(0x0D)
program.send(:show_deathmatch_settings)
input.finish
assert(program.send(:deathmatch_preferences)['keys'] == GameRoomDeathmatch::Preferences.default_keys, 'Restoring defaults failed')
puts 'PASS native restore-default confirmation and persistence'

input = driver
sound_keys(input)
program.fail_save = true
before = program.send(:deathmatch_preferences)
begin
  program.send(:show_deathmatch_settings)
  raise 'A failed settings write was ignored'
rescue IOError
end
input.finish
assert(program.send(:deathmatch_preferences) == before && program.send(:deathmatch_hrtf?), 'Failed save changed live preferences')
program.fail_save = false
puts 'PASS failed write preserves active preferences'

spatial = Object.new.extend(GameRoomDeathmatch::SpatialAudio)
spatial.instance_variable_set(:@program, program)
spatial.instance_variable_set(:@hrtf, true)
rebuilds = []
spatial.define_singleton_method(:rebuild_voices) { rebuilds << true }
program.send(:save_deathmatch_hrtf, false)
spatial.refresh_preferences
spatial.refresh_preferences
assert(rebuilds.length == 1 && !spatial.instance_variable_get(:@hrtf), 'HRTF preferences did not rebuild exactly once')
audio = Object.new
samples = []
audio.define_singleton_method(:announce_weapon) { |id| samples << id; true }
client = GameRoomDeathmatch::Client.allocate
client.instance_variable_set(:@program, program)
client.instance_variable_set(:@audio, audio)
client.instance_variable_set(:@side, 0)
assert(client.send(:announce_weapon, 0) == false && samples.empty?, 'Speech still played a sample')
input = driver
sound_keys(input)
program.send(:show_deathmatch_settings)
input.finish
assert(client.send(:announce_weapon, 0) && samples == [0], 'Samples did not preserve recorded names')
puts 'PASS live HRTF refresh and weapon-name speech/sample seam'

require_relative '../../support/deathmatch_client'
require File.join(EltenTestHost.root, 'src/ui/controls/menu')

def settings_entry(program, client = nil)
  users = ListBox.new(['Alice'], header: 'Users', quiet: true)
  form = GameRoomUI::Form.new([users], program: program, quiet: true)
  layout = Struct.new(:form, :users, :back_button, :selected_participant).new(form, users, nil, 'Alice')
  game = GameRoomGames::Deathmatch.new
  callback = GameRoomParticipantMenu.settings_callback(game, program: program, client: client)
  GameRoomParticipantMenu.bind(layout, available: -> { [] }, game: game, settings: callback) { raise 'Unexpected table write' }
  menu = EltenAPI::Controls.const_get(:Menu).new
  form.context(menu, false)
  entry = menu.instance_variable_get(:@options).find { |item| item.is_a?(Array) && item[3] == 'p' }
  assert(entry && entry.first == 'Deathmatch settings', 'Native table menu lacks the Ctrl+P binding')
  assert(GameRoomContextHelp.field_tips(users).any? { |text| text.include?('Ctrl+P') }, 'Ctrl+P is absent from help')
  entry[1]
end

input = driver
waiting_entry = settings_entry(program)
input.key(0x1B)
waiting_entry.call
input.finish
h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob])
begin
  h.advance(4)
  %w[Alice Bob].each do |name|
    client = h.clients.fetch(name)
    client.instance_variable_set(:@program, program)
    surface = h.surfaces.fetch(name)
    applied = []
    surface.define_singleton_method(:apply_preferences) { |values| applied << values }
    input = driver
    origin = h.now
    input.advance = lambda do
      h.now = origin + input.now
      surface.controls = {forward: 1, strafe: 1, fire: true, commands: ['jump']}
      h.clients.each { |other, value| value.frame unless other == name }
    end
    entry = settings_entry(program, client)
    before_steps = h.clients['Alice'].engine.steps.length
    before_events = h.channels.fetch(name).event_sent.length
    sound_keys(input)
    entry.call
    input.finish
    assert(h.clients['Alice'].engine.steps.length > before_steps, 'The settings modal stopped match progress')
    assert(h.channels.fetch(name).event_sent.length == before_events, 'The settings modal sent a combat command')
    steps = h.clients['Alice'].engine.steps[before_steps..]
    seat = name == 'Alice' ? 0 : 1
    # Remote neutral input also carries life/trigger metadata. Check the actual
    # controls without treating that transport envelope as a movement command.
    neutral = GameRoomDeathmatch::Client::NEUTRAL
    unexpected = steps.map { |_, inputs| inputs[seat] }.compact.reject do |input|
      input.slice(*neutral.keys) == neutral &&
        (input.keys - neutral.keys - %i[life press held]).empty? && !input[:held]
    end
    assert(unexpected.empty?, "Modal input moved/fired for #{name}: #{unexpected.first.inspect}")
    assert(applied.last == program.send(:deathmatch_preferences), 'Save did not apply preferences to the attached arena')
    assert(!client.instance_variable_get(:@settings_open) && !client.instance_variable_get(:@input_enabled), 'Input guard leaked on close')
    input.advance = nil
    surface.clear_input
    program.define_singleton_method(:show_deathmatch_settings) { |**_| raise IOError, 'dialog failed' }
    begin
      client.show_settings
      raise 'UI failure was swallowed'
    rescue IOError
    ensure
      program.singleton_class.remove_method(:show_deathmatch_settings)
    end
    assert(!client.instance_variable_get(:@settings_open), 'UI failure left the client in settings mode')
  end

  client = h.clients.fetch('Alice')
  input = driver
  spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
    viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
  arena = GameSurfaces::DeathmatchSurface.new(spec)
  form = GameRoomUI::Form.new(arena.fields, program: program, quiet: true)
  client.attach_view(form, arena)
  origin = h.now
  input.advance = -> { h.now = origin + input.now; h.clients.fetch('Bob').frame }
  input.key(0x28).key(0x28).key(0x09).key(0x0D).key(0x2E).key(0x09).key(0x0D)
  input.key(0x09).key(0x0D).key(0x54).key(0x0D).key(0x1B).key(0x09).key(0x09).key(0x0D)
  client.show_settings
  input.finish
  assert(program.send(:deathmatch_preferences)['keys']['forward'] == [0x26, 0x54], 'Running key editor did not save T instead of W')
  keyboard = DeathmatchClientTest::KeyboardDriver.new(h)
  $native_tutorial_driver = keyboard
  keyboard.snapshot([], [])
  form.focus
  keyboard.frame(form)
  client.frame
  before_y = client.engine.players.first.y
  keyboard.frame(form, [[0x54, true, keyboard.state([0x54])]], held: [0x54])
  client.frame
  assert(client.engine.players.first.y > before_y, 'Saved T did not move the already attached arena through Client#frame')
  keyboard.frame(form, [[0x54, false]])
  client.frame
  before_y = client.engine.players.first.y
  keyboard.frame(form, [[0x57, true, keyboard.state([0x57])]], held: [0x57])
  client.frame
  assert(client.engine.players.first.y == before_y, 'Removed W still moved the already attached arena')
  puts 'PASS saving a remap during play moves the live client with T, not W, without recreating its arena'
ensure
  h.close
end
puts 'PASS native Ctrl+P menu/help in waiting and running tables; host/guest modal progress, neutral input, live apply and error cleanup'
