require_relative '../../support/background_help_native'
require_relative '../../support/deathmatch_client'
module GameSurfaces; module ActionEmitter; end; end
require_relative '../../../lib/game_surfaces/deathmatch_surface'

preferences = GameRoomDeathmatch::Preferences
expected = {'forward'=>[87,38], 'backward'=>[83,40], 'left'=>[65], 'right'=>[68],
  'turn_left'=>[74,37], 'turn_right'=>[76,39], 'snap_left'=>[85], 'snap_right'=>[79],
  'quarter_left'=>[81], 'quarter_right'=>[69], 'attack'=>[75,162,163], 'jump'=>[32],
  'reload'=>[82,160,161], 'weapon_previous'=>[219], 'weapon_next'=>[221], 'turn_around'=>[188], 'ability_left'=>[77], 'ability_right'=>[190]}
[49,50,51,52,53,54,55,56,57,48,189,187].each_with_index { |code, id| expected["weapon_select_#{id}"] = [code] }
assert(preferences.default_keys == expected, 'Default physical keys differ from v6')
assert(preferences.normalize(nil)['keys'] == expected && preferences.normalize([])['keys'] == expected, 'Missing settings lost defaults')
malformed = preferences.normalize('keys' => {'forward' => ['W', nil, true, -1, 500, 0x48], 'unknown' => [65],
  'backward' => [], 'jump' => [0xA2, 0xA0, 32, 32]}, 'weapon_name_voice' => 3)
assert(malformed['keys']['forward'] == expected['forward'] && malformed['keys']['backward'].empty?, 'Invalid/default/empty normalization differs')
assert(malformed['keys']['jump'] == [32] && !malformed['keys'].key?('unknown') && malformed['weapon_name_voice'] == 'samples', 'Invalid keys or actions survived')
preferences::RESERVED.each_key { |code| assert(!preferences.valid_key?('attack', code) && preferences.refusal('attack', code), 'Reserved key accepted') }
assert(preferences.valid_key?('attack', 0xA2) && !preferences.valid_key?('forward', 0xA2), 'Ctrl restriction differs')
assert(preferences.valid_key?('reload', 0xA0) && !preferences.valid_key?('attack', 0xA0), 'Shift restriction differs')
assert(!preferences.valid_key?('snap_left', 0x53) && preferences.refusal('snap_right', 0x53).include?('Shift+S'), 'Implicit snap modifier shadows the fixed score shortcut')
puts 'PASS complete v6 defaults, malformed persistence, empty assignments and reserved/modifier validation'

clock = Struct.new(:now).new(0.0)
driver = DeathmatchClientTest::KeyboardDriver.new(clock)
$native_tutorial_driver = driver
EltenAPI::KeyboardState.reset
spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
  viewer: 0, scores: [0,0], deaths: [0,0], finished: false, can_join: false)
surface = GameSurfaces::DeathmatchSurface.new(spec)
field = surface.fields.first
field.instance_variable_set(:@clock, -> { clock.now })
form = GameRoomUI::Form.new(surface.fields, quiet: true)
form.focus
step = ->(code = nil, held = []) do
  events = code ? [[code, true, driver.state(held + [code])]] : []
  events << [code, false] if code && !held.include?(code)
  driver.frame(form, events, held: held)
  surface.input(form)
end
expected.each do |action, old_codes|
  step.call
  keys = preferences.default_keys
  keys[action] = [0x43]
  surface.apply_preferences('keys' => keys)
  input = step.call(0x43, [0x43])
  case action
  when 'forward', 'backward'
    assert(input[:forward] == (action == 'forward' ? 1 : -1), "Remapped #{action} did not move")
  when 'left', 'right'
    assert(input[:strafe] == (action == 'right' ? 1 : -1), "Remapped #{action} did not strafe")
  when 'turn_left', 'turn_right', 'snap_left', 'snap_right', 'quarter_left', 'quarter_right', 'turn_around'
    degrees = {'turn_left'=>-1, 'turn_right'=>1, 'snap_left'=>-45, 'snap_right'=>45, 'quarter_left'=>-90, 'quarter_right'=>90, 'turn_around'=>180}
    assert(input[:aim] == degrees[action], "Remapped #{action} angle differs")
  when 'attack'
    assert(input[:fire], 'Remapped attack did not fire')
  when 'ability_left', 'ability_right'
    assert(input[:commands].empty?, 'Legacy Soldier acquired a profession ability')
  else
    assert(input[:commands] == [action], "Remapped #{action} command differs: #{input}")
  end
  assert(field.key_processed(:c), 'Remapped key was not claimed by the field')
  assert(field.get_tips.any? { |tip| tip.start_with?('C: ') }, 'Remapped help is missing')
  step.call
  old_codes.each do |code|
    step.call
    input = step.call(code, [code])
    step.call
    released = surface.input(form)
    assert(!input[:fire] && input[:aim] == 0 && input[:forward] == 0 && input[:strafe] == 0 &&
      input[:commands].empty? && released[:commands].empty?, "Removed key #{code} still performs #{action}: #{input}")
  end
end
puts 'PASS every configurable action remapped through native KeyboardState/field; removed defaults are inactive'

step.call
keys = preferences.default_keys
keys['attack'] = [0xA3]
keys['reload'] = [0xA1]
surface.apply_preferences('keys' => keys)
[0xA2, 0xA3].each do |code|
  step.call
  assert(step.call(code)[:fire] == (code == 0xA3), 'Removing one Ctrl key changed the other side')
end
[0xA0, 0xA1].each do |code|
  step.call
  result = step.call(code)
  assert(result[:commands] == (code == 0xA1 ? ['reload'] : []), 'Removing one Shift key changed tap semantics')
end
step.call
keys['snap_left'] = [0x43]
surface.apply_preferences('keys' => keys)
events = [[0xA1,true,driver.state([0x10,0xA1])], [0x43,true,driver.state([0x10,0xA1,0x43])], [0x43,false], [0xA1,false]]
driver.frame(form, events)
input = surface.input(form)
assert(input[:aim] == -90 && field.take_snap == false, "Shift+remapped snap lost doubling/compass consumption: #{input}")
step.call
surface.apply_preferences(nil)
assert(field.get_tips.include?('W: move forward.') && field.get_tips.include?('1: select MK-14.'), 'Default help was not restored')
puts 'PASS independently configurable Ctrl/Shift sides, remapped Shift snap and restored default help'
