require_relative '../../support/deathmatch_settings'
require_relative '../../support/localization'

class Program
  def self.server_app(**options); @server_app_uuid = options.fetch(:uuid); end
  def self.server_app_uuid; @server_app_uuid; end
  def self.app_runtime; nil; end
end
require_relative '../../../__app'

class EchoSettingsProgram < EltenGameRoom
  attr_reader :writes, :contents

  def initialize(state)
    @contents, @writes = JSON.generate(state), 0
  end

  def read_json(path, default:)
    assert(path == 'settings.json', 'Unexpected settings read')
    JSON.parse(@contents)
  end

  def update_json(path, default:)
    @contents = JSON.generate(yield read_json(path, default: default))
    @writes += 1
  end
end

def echo_input
  EltenAPI::KeyboardState.reset
  SpeechOutput.reset
  $native_tutorial_driver = DeathmatchSettingsDriver.new
end

def echo_focus(form, index, *texts)
  assert(form.index == index, "Expected focus #{index}, got #{form.index}")
  texts.each do |text|
    assert(SpeechOutput.queue.any? { |line| line.include?(text) }, "Focus omitted #{text.inspect}: #{SpeechOutput.queue.inspect}")
  end
end

%w[en pl].each do |language|
  GameRoomTestLocalization.use_language(language)
  echo_label, strength_label, default_label = language == 'pl' ?
    ['Echolokacja moich kroków', 'Siła echa', '+6 dB (domyślnie)'] :
    ['Echolocation of my footsteps', 'Echo strength', '+6 dB (default)']
  natural_label = language == 'pl' ? '0 dB (poziom naturalny)' : '0 dB (natural level)'
  labels = [natural_label, '+3 dB', default_label, '+9 dB', '+12 dB']
  v7 = {'weapon_name_voice' => 'speech', 'keys' => GameRoomDeathmatch::Preferences.default_keys}
  v7['keys']['forward'] = [0x54]
  initial = {'deathmatch' => v7, 'deathmatch_hrtf' => true}
  program = EchoSettingsProgram.new(initial)
  input = echo_input
  input.key(0x28) { |form| assert(form.instance_variable_get(:@hidden)[1..10].all? && !form.instance_variable_get(:@hidden)[11], 'General exposes game settings or hides aim assist') }
  input.key(0x09) do |form|
    hidden = form.instance_variable_get(:@hidden)
    assert(hidden[1..4].none? && hidden[5..6].all?, 'Sound does not exclusively expose its four fields')
    assert(form.fields[2].instance_of?(CheckBox) && form.fields[3].instance_of?(ListBox), 'Echo controls are not native')
    assert(form.fields[2].label == echo_label && form.fields[3].header == strength_label, 'Echo labels differ')
    assert(form.fields[2].checked == true, 'Missing v7 echo preference did not check the new field')
  end
  input.key(0x09) { |form| echo_focus(form, 1, 'HRTF') }
  input.key(0x20) { |form| echo_focus(form, 2, echo_label, 'ticked') }
  input.key(0x09) do |form|
    assert(!form.fields[2].checked && SpeechOutput.queue.include?('unchecked'), 'Echo toggle did not announce its new state')
  end
  input.key(0x23) do |form|
    echo_focus(form, 3, strength_label, default_label)
    assert(form.fields[3].options == labels && form.fields[3].index == 2, 'Echo strengths/default differ')
  end
  input.key(0x09) { |form| echo_focus(form, 3, '+12 dB') }
  input.key(0x09).key(0x09).key(0x09).key(0x28)
  input.key(0x26) do |form|
    hidden = form.instance_variable_get(:@hidden)
    assert(hidden[1..4].all? && hidden[5..6].none?, 'Key configuration exposes sound fields')
  end
  input.key(0x09).key(0x09)
  input.key(0x09) { |form| echo_focus(form, 2, echo_label, 'unticked') }
  input.key(0x09) { |form| echo_focus(form, 3, strength_label, '+12 dB') }
  input.key(0x09).key(0x0D) { |form| assert(form.index == 13, 'Sound Tab did not reach Save') }
  program.send(:show_deathmatch_settings)
  input.finish
  expected = v7.merge('echo' => false, 'echo_strength' => 12, 'aim_assist' => true, 'match_log' => false,
    'character_voices' => GameRoomDeathmatch::CharacterVoices.normalize(nil))
  assert(program.writes == 1, 'Save did not write settings once')
  stored = JSON.parse(program.contents)
  assert(stored['deathmatch'] == expected && stored['deathmatch_hrtf'] == true, 'Save lost v7 values or coupled echo to HRTF')
  assert(program.send(:deathmatch_preferences) == expected, 'Save did not apply live preferences')
  assert(initial['deathmatch'] == v7 && !v7.key?('echo'), 'Dialog mutated its input v7 settings')

  [:cancel, :escape].each do |dismissal|
    input = echo_input
    input.key(0x28).key(0x09).key(0x09)
    input.key(0x20) { |form| echo_focus(form, 2, echo_label, 'unticked') }
    input.key(0x09).key(0x24) { |form| echo_focus(form, 3, strength_label, '+12 dB') }
    input.key(nil) do |form|
      assert(form.fields[2].checked && form.fields[3].index == 0, 'Cancel test did not change both echo controls')
    end
    if dismissal == :cancel
      input.key(0x09).key(0x09).key(0x09).key(0x0D) { |form| assert(form.index == 14, 'Cancel button is not focused') }
    else
      input.key(0x1B)
    end
    program.send(:show_deathmatch_settings)
    input.finish
    assert(program.writes == 1 && JSON.parse(program.contents) == stored, "#{dismissal} wrote settings")
    assert(program.send(:deathmatch_preferences) == expected, "#{dismissal} changed live preferences")
  end
  reopened = EchoSettingsProgram.new(JSON.parse(program.contents))
  assert(reopened.send(:deathmatch_preferences) == expected, 'Echo settings did not survive a new program instance')
  puts "PASS #{language}: native echo order, Sound-only visibility, focus/state readouts, v7 preservation, Save, Cancel, Escape and reload"

  [0, 3, 6, 9, 12].each_with_index do |strength, index|
    input = echo_input
    input.key(0x28).key(0x09).key(0x09).key(0x20).key(0x09).key(0x24)
    index.times { input.key(0x28) }
    input.key(0x0D) { |form| echo_focus(form, 3, labels[index]) }
    result = GameRoomDeathmatch::Settings.new({'echo' => false}, hrtf: false, program: Object.new).wait
    input.finish
    assert(result[:preferences]['echo'] == true && result[:preferences]['echo_strength'] == strength, 'Native selection saved the wrong strength')
    assert(result[:hrtf] == false, 'Echo depended on or enabled HRTF')
  end
  puts "PASS #{language}: each strength selected by native keyboard, echo enabled independently of disabled HRTF"
end
