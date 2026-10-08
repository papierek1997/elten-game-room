require_relative '../../support/deathmatch_settings'
require_relative '../../support/localization'
require_relative '../../../lib/deathmatch/settings'

FAILURES = []

def check_accessibility(label)
  yield
  puts "PASS #{label}"
rescue StandardError => error
  FAILURES << "#{label}: #{error.message}"
  warn "FAIL #{FAILURES.last}"
end

def settings_input
  EltenAPI::KeyboardState.reset
  SpeechOutput.reset
  $native_tutorial_driver = DeathmatchSettingsDriver.new
end

def run_settings(input, values = nil)
  result = GameRoomDeathmatch::Settings.new(values, hrtf: true, program: Object.new).wait
  input.finish
  result
end

def open_keys(input)
  input.key(0x28).key(0x28).key(0x09).key(0x0D)
end

def assert_focus(form, index, text)
  assert(form.index == index, "Wrong return focus: #{form.index}, expected #{index}")
  assert(SpeechOutput.queue.any? { |line| line.include?(text) }, "Return focus omitted #{text.inspect}: #{SpeechOutput.queue.inspect}")
end

check_accessibility('translated names for navigation, numeric keypad, OEM and reserved keys') do
  GameRoomTestLocalization.use_language('en')
  expected = {0x24 => 'Home', 0x23 => 'End', 0x21 => 'Page Up', 0x22 => 'Page Down',
    0x2D => 'Insert', 0x2E => 'Delete', 0x08 => 'Backspace', 0x5D => 'Applications',
    0x14 => 'Caps Lock', 0x60 => 'Numpad 0', 0x69 => 'Numpad 9', 0x6A => 'Numpad multiply',
    0x6E => 'Numpad decimal', 0x90 => 'Num Lock', 0x91 => 'Scroll Lock', 0x87 => 'F24',
    0xE2 => 'OEM 102 (ISO backslash)', 0xDF => 'OEM 8'}
  expected.each do |code, name|
    assert(GameRoomDeathmatch::Preferences.key_name(code) == name, "Key #{code} has no readable name")
  end
  (1..255).each do |code|
    name = GameRoomDeathmatch::Preferences.key_name(code)
    assert(!name.empty? && name != code.to_s, "Raw virtual-key number #{code}")
  end
  [0x14, 0x60, 0x6A, 0x87, 0xE2, 0xDF].each do |code|
    assert(!GameRoomDeathmatch::Preferences.valid_key?('forward', code), 'A label expanded the set of configurable keys')
  end
end

[['en', 0x24, 'Home', 'History navigation'], ['en', 0x2E, 'Delete', 'Delete'],
 ['en', 0x60, 'Numpad 0', 'Unsupported key'], ['en', 0xE2, 'OEM 102 (ISO backslash)', 'Unsupported key'],
 ['pl', 0x5D, 'Klawisz aplikacji', 'Menu kontekstowe']].each do |language, code, name, function|
  check_accessibility("native capture and refusal: #{language} #{name}") do
    GameRoomTestLocalization.use_language(language)
    input = settings_input
    open_keys(input)
    input.key(0x09).key(0x0D).key(code) { SpeechOutput.reset }
    input.key(0x0D) { assert(SpeechOutput.queue.include?(name), "Captured name not spoken: #{SpeechOutput.queue.inspect}") }
    input.key(0x1B) do |form|
      assert(form.fields.first.options.length == 2, 'Reserved key was added')
      message = language == 'pl' ? "Klawisz #{name} jest zarezerwowany: #{function}." : "Key #{name} is reserved: #{function}."
      assert(SpeechOutput.queue.include?(message), "Refusal missing or interrupted: #{SpeechOutput.queue.inspect}")
    end
    input.key(0x1B)
    run_settings(input)
  end
end

GameRoomTestLocalization.use_language('en')
[[[0x12], 'Alt', 'Menu modifier'], [[0x12, 0xA4], 'Left Alt', 'Menu modifier'],
 [[0x12, 0xA5], 'Right Alt', 'Menu modifier'], [[0x5B], 'Left Windows', 'Windows shortcuts'],
 [[0x5C], 'Right Windows', 'Windows shortcuts']].each do |codes, name, function|
  check_accessibility("standalone #{name} is not a chord") do
    input = settings_input
    open_keys(input)
    input.key(0x09).key(0x0D).key(codes) { SpeechOutput.reset }
    input.key(0x0D) { assert(SpeechOutput.queue == [name], "Self-modifier leaked into capture: #{SpeechOutput.queue.inspect}") }
    input.key(0x1B) do
      assert(SpeechOutput.queue.include?("Key #{name} is reserved: #{function}."), "Incorrect modifier refusal: #{SpeechOutput.queue.inspect}")
    end
    input.key(0x1B)
    run_settings(input)
  end
end

check_accessibility('delete yes/no and empty-list focus; Escape and Close restore the action list') do
  input = settings_input
  open_keys(input)
  input.key(0x2E).key(0x1B) { SpeechOutput.reset }
  input.key(0x2E) { |form| assert_focus(form, 0, 'W') }
  input.key(0x09).key(0x0D) { SpeechOutput.reset }
  input.key(0x1B) { |form| assert_focus(form, 0, 'Up arrow'); SpeechOutput.reset }
  input.key(0x0D) { |form| assert_focus(form, 5, 'Move forward: Up arrow') }
  input.key(0x2E).key(0x09).key(0x0D) { SpeechOutput.reset }
  input.key(0x09) { |form| assert_focus(form, 0, 'Empty list') }
  input.key(0x09).key(0x0D) { SpeechOutput.reset }
  input.key(0x1B) { |form| assert_focus(form, 5, 'Move forward: No keys') }
  run_settings(input)
end

check_accessibility('capture save/cancel, duplicate and overwrite yes/no restore key-list focus') do
  input = settings_input
  open_keys(input)
  input.key(0x09).key(0x0D).key(0x54).key(0x0D) { SpeechOutput.reset }
  input.key(0x09) { |form| assert_focus(form, 0, 'T') }
  input.key(0x0D).key(0x59).key(0x1B) { SpeechOutput.reset }
  input.key(0x09) { |form| assert_focus(form, 0, 'T') }
  input.key(0x0D).key(0x54).key(0x0D) { SpeechOutput.reset }
  input.key(0x09) do |form|
    assert_focus(form, 0, 'T')
    assert(SpeechOutput.queue.include?('Key T is already assigned to this action.'), 'Duplicate warning was interrupted')
  end
  input.key(0x0D).key(0x51).key(0x0D).key(0x1B) { SpeechOutput.reset }
  input.key(0x09) { |form| assert_focus(form, 0, 'T') }
  input.key(0x0D).key(0x51).key(0x0D).key(0x09).key(0x0D) { SpeechOutput.reset }
  input.key(0x1B) { |form| assert_focus(form, 0, 'Q'); SpeechOutput.reset }
  input.key(0x1B) { |form| assert_focus(form, 5, 'Move forward: W, Up arrow, T, Q') }
  run_settings(input)
end

check_accessibility('deleting the last row clamps the selection before announcing the remaining key') do
  input = settings_input
  open_keys(input)
  input.key(0x28).key(0x2E).key(0x09).key(0x0D) { SpeechOutput.reset }
  input.key(0x1B) do |form|
    assert(form.fields.first.index == 0 && form.fields.first.options == ['W'], 'Deleted row left a stale cursor')
    assert_focus(form, 0, 'W')
  end
  input.key(0x1B)
  run_settings(input)
end

check_accessibility('restore yes/no restores action-list focus with current bindings') do
  input = settings_input
  input.key(0x28).key(0x28).key(0x09).key(0x09).key(0x0D).key(0x1B) { SpeechOutput.reset }
  input.key(0x09) { |form| assert_focus(form, 5, 'Move forward: T') }
  input.key(0x0D).key(0x09).key(0x0D) { SpeechOutput.reset }
  input.key(0x1B) { |form| assert_focus(form, 5, 'Move forward: W, Up arrow') }
  run_settings(input, 'keys' => {'forward' => [0x54]})
end

raise FAILURES.join("\n") unless FAILURES.empty?
