ENV['ELTEN_TEST_NATIVE_UI'] = '1'
require_relative '../../support/binary_rules_load'
require_relative '../../support/deathmatch_settings'
Object.send(:remove_method, :speak)
assert(GameRoomDeathmatch::KeyCapture.instance_method(:speak).owner == EltenAPI::Speech, 'Binary settings must use native speech')

%w[en pl ru].each do |language|
  GameRoomTestLocalization.use_language(language)
  EltenAPI::KeyboardState.reset
  input = DeathmatchSettingsDriver.new
  $native_tutorial_driver = input
  input.key(0x28).key(0x09) do |form|
    expected = language == 'pl' ? ['Ogólne', 'Dźwięk', 'Konfiguracja klawiszy', 'Głosy postaci', 'Opcje zaawansowane'] :
      ['General', 'Sound', 'Key configuration', 'Character voices', 'Advanced options']
    expected[-1] = 'Дополнительные настройки' if language == 'ru'
    assert(form.fields.first.options[1..] == expected[1..], "Binary category labels are untranslated for #{language}")
    form.fields.each do |field|
      text = field.respond_to?(:header) ? field.header : nil
      assert(text.encoding == Encoding::UTF_8 && text.valid_encoding?, 'Binary header was not normalized') if text.is_a?(String)
    end
    expected_echo = language == 'pl' ? 'Echolokacja moich kroków' : 'Echolocation of my footsteps'
    assert(form.fields[2].label == expected_echo, 'Binary echo checkbox label was not translated')
    texts = [form.fields[2].label] + form.fields[3].options
    assert(texts.all? { |text| text.encoding == Encoding::UTF_8 && text.valid_encoding? }, 'Binary echo text was not normalized')
  end
  input.key(0x20).key(0x09).key(0x20).key(0x09)
  input.key(0x28) do |form|
    assert(form.index == 3 && form.fields[3].index == 2, 'Binary echo strength lost its default or focus')
    expected = language == 'pl' ? '+6 dB (domyślnie)' : '+6 dB (default)'
    assert(form.fields[3].options[2] == expected, 'Binary echo default label was not translated')
    assert(SpeechOutput.queue.any? { |text| text.include?(expected) }, 'Binary echo strength focus did not speak its value')
  end
  input.key(0x09).key(0x20).key(0x09).key(0x0D)
  result = GameRoomDeathmatch::Settings.new(nil, hrtf: true, program: Object.new).wait
  input.finish
  assert(result[:hrtf] == false && result[:preferences]['weapon_name_voice'] == 'speech', 'Binary controls changed Save semantics')
  assert(result[:preferences]['echo'] == false && result[:preferences]['echo_strength'] == 9, 'Binary controls did not save echo preferences')
  labels = GameRoomDeathmatch::Settings.new(nil, hrtf: true, program: Object.new).send(:action_labels)
  assert(labels.all? { |label| label.valid_encoding? && label.encoding == Encoding::UTF_8 }, 'Action labels have invalid encoding')
  assert(labels[4] == 'Obrót w lewo: J, Strzałka w lewo', 'Polish action/key names were not translated') if language == 'pl'
  expected_cardinals = language == 'pl' ? [
    'Obróć się do poprzedniego głównego kierunku świata (przeciwnie do ruchu wskazówek zegara): Q',
    'Obróć się do następnego głównego kierunku świata (zgodnie z ruchem wskazówek zegara): E'
  ] : ['Turn to the previous cardinal direction (anticlockwise): Q', 'Turn to the next cardinal direction (clockwise): E']
  assert(labels[8, 2] == expected_cardinals, "Binary Ctrl+P has obsolete cardinal labels for #{language}")
  names = (1..255).map { |code| GameRoomDeathmatch::Preferences.key_name(code) }
  assert(names.all? { |name| name.valid_encoding? && name.encoding == Encoding::UTF_8 }, 'Captured key names have invalid encoding')
  expected_numpad = language == 'pl' ? 'Numeryczne 0' : 'Numpad 0'
  assert(GameRoomDeathmatch::Preferences.key_name(0x60) == expected_numpad, 'Binary numeric-key template is untranslated')
  expected_unknown = language == 'pl' ? 'Nieznany klawisz 0xFF' : 'Unknown key 0xFF'
  assert(GameRoomDeathmatch::Preferences.key_name(0xFF) == expected_unknown, 'Binary fallback-key template is untranslated')
  input = DeathmatchSettingsDriver.new
  $native_tutorial_driver = input
  input.key(0x28).key(0x28).key(0x09).key(0x0D).key(0x09).key(0x0D).key(0xE2) { SpeechOutput.reset }
  input.key(0x0D) do
    name = language == 'pl' ? 'OEM 102 (odwrotny ukośnik ISO)' : 'OEM 102 (ISO backslash)'
    assert(SpeechOutput.queue == [name], "Binary capture omitted the key name for #{language}")
  end
  input.key(0x1B) do |form|
    assert(form.index == 0 && SpeechOutput.queue.length == 2, 'Binary capture did not restore focus and queue the refusal')
    assert(SpeechOutput.queue.all?(&:valid_encoding?), 'Binary capture refusal has invalid encoding')
  end
  input.key(0x1B)
  GameRoomDeathmatch::Settings.new(nil, hrtf: true, program: Object.new).wait
  input.finish
end
%w[lib/deathmatch/settings.rb lib/deathmatch/preferences.rb].each do |path|
  assert(BinaryRulesLoad.instance_variable_get(:@loaded)[File.join(BinaryRulesLoad::ROOT, path)], "Non-binary source leaked: #{path}")
end
puts 'PASS binary Deathmatch settings: native EN/PL/RU-fallback checkbox focus, Save, categories, action/key labels and capture/refusal'
