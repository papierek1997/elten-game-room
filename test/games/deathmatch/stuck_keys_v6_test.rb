require_relative '../../support/background_help_native'
require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'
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
field = surface.fields.first
field.instance_variable_set(:@clock, -> { clock.now })
form = GameRoomUI::Form.new(surface.fields, quiet: true)
form.focus
stuck = []
step = ->(events = [], held = []) do
  driver.frame(form, events, held: (stuck + held).uniq)
  surface.input(form)
end
press = ->(keys, extra = []) { keys.map { |code| [code, true, driver.state((stuck + extra + keys).uniq)] } }
release = ->(keys) { keys.map { |code| [code, false] } }
tap = ->(key, modifiers = []) do
  modifiers.each_with_index.map { |code, index| [code, true, driver.state((stuck + modifiers[0..index]).uniq)] } +
    [[key, true, driver.state((stuck + modifiers + [key]).uniq)], [key, false]] + release.call(modifiers.reverse)
end
host_shortcut = ->(letter) { field.send(:main_shortcut_pressed?, letter, first: true) }
lose_release = ->(code) do
  step.call(press.call([code]), [code])
  stuck << code
  step.call
end
forget = ->(code) do
  stuck.delete(code)
  step.call(release.call([code]))
  step.call
end

[0x09, 0xFF, 0x01, 0x02, 0x70, 0x14].each do |code|
  lose_release.call(code)
  [0xA2, 0xA3, 0x11].each do |control|
    step.call
    input = step.call(tap.call(control))
    assert(input[:fire], "A key #{code} whose release was lost blocks the #{control} Ctrl tap")
    step.call(press.call([control]), [control])
    input = step.call([], [control])
    assert(input[:fire], "A key #{code} whose release was lost stops held #{control} firing")
    step.call(release.call([control]))
  end
  step.call
  input = step.call(tap.call(0x4B))
  assert(input[:fire], "A key #{code} whose release was lost blocks K")
  forget.call(code)
end

[0x09, 0x70, 0x52, 0x31, 0xDB, 0x5A].each do |code|
  step.call
  input = step.call(tap.call(code, [0xA2]))
  assert(!input[:fire] && input[:commands].empty?, "Ctrl+#{code} fired or issued a game command")
  step.call(press.call([0xA2]), [0xA2])
  step.call(press.call([code], [0xA2]), [0xA2, code])
  step.call(release.call([code]), [0xA2])
  input = step.call([], [0xA2])
  assert(!input[:fire], "A released Ctrl+#{code} shortcut resumed firing while Ctrl stayed held")
  step.call(release.call([0xA2]))
  step.call
  input = step.call(tap.call(0xA2))
  assert(input[:fire], "Ctrl stayed blocked after the Ctrl+#{code} shortcut was fully released")
end

[0x01, 0x02, 0x04, 0x14, 0x90, 0x91].each do |code|
  step.call
  step.call(press.call([0xA3]), [0xA3])
  input = step.call(press.call([code], [0xA3]), [0xA3, code])
  assert(input[:fire], "Ctrl firing stopped when a mouse button or toggle key #{code} was pressed")
  step.call(release.call([code]), [0xA3])
  step.call(release.call([0xA3]))
end

lose_release.call(0x09)
%w[q w r].each do |letter|
  code = letter.upcase.ord
  step.call
  driver.frame(form, press.call([0xA2]), held: stuck + [0xA2])
  driver.frame(form, press.call([code], [0xA2]), held: stuck + [0xA2, code])
  assert(host_shortcut.call(letter), "Host Ctrl+#{letter.upcase} is no longer recognised in the Deathmatch field")
  input = surface.input(form)
  assert(!input[:fire] && input[:commands].empty?, 'Ctrl+R reloaded or fired as well as reaching the host') if letter == 'r'
  step.call(release.call([code, 0xA2]))
  step.call
end
forget.call(0x09)

[0x10, 0x12, 0x5B].each do |modifier|
  step.call(press.call([modifier]), [modifier])
  stuck << modifier
  surface.clear_input
  step.call
  input = step.call(press.call([0x57]), [0x57])
  assert(input[:forward] == 1, "A modifier #{modifier} held before focus with a lost release blocks walking")
  step.call(release.call([0x57]))
  input = step.call(tap.call(0x4B))
  assert(input[:fire], "A modifier #{modifier} with a lost release blocks K")
  input = step.call(tap.call(0xA2))
  assert(input[:fire], "A modifier #{modifier} with a lost release blocks Ctrl firing")
  input = step.call(tap.call(0x52))
  assert(input[:commands] == ['reload'], "A modifier #{modifier} with a lost release blocks R")
  assert(!field.modifiers_held?, "A modifier #{modifier} with a lost release disables the mouse")
  forget.call(modifier)
  step.call(press.call([modifier]), [modifier])
  input = step.call(press.call([0x57], [modifier]), [modifier, 0x57])
  assert(input[:forward] == 0 && field.modifiers_held?, "A real #{modifier} press after the lost release was recovered no longer blocks walking and the mouse")
  step.call(release.call([0x57, modifier]))
  step.call
  input = step.call(press.call([0x57]), [0x57])
  assert(input[:forward] == 1, "Walking stayed blocked after a real #{modifier} release")
  step.call(release.call([0x57]))
end

step.call(press.call([0x10]), [0x10])
stuck << 0x10
surface.clear_input
step.call
input = step.call(press.call([0x55]), [0x55])
assert(input[:aim] == -45, "A Shift with a lost release changed the U turn to #{input[:aim]}")
step.call(release.call([0x55]))
forget.call(0x10)
step.call(press.call([0x10]), [0x10])
input = step.call(press.call([0x55], [0x10]), [0x10, 0x55])
assert(input[:aim] == -90, "A real Shift+U after the lost Shift release was recovered turned #{input[:aim]}")
step.call(release.call([0x55, 0x10]))
step.call
[[0xA0, 0xA1], [0xA4, 0xA5]].each do |old, other|
  generic = old == 0xA0 ? 0x10 : 0x12
  step.call(press.call([generic, old]), [generic, old])
  stuck.concat([generic, old])
  surface.clear_input
  step.call
  step.call(press.call([other]), [other])
  input = step.call(press.call([0x57], [other]), [other, 0x57])
  assert(input[:forward] == 0 && field.modifiers_held?, "A real #{other} press was hidden by the lost #{old} release")
  step.call(release.call([0x57, other]))
  stuck -= [generic, old]
  step.call(release.call([generic, old]))
  step.call
end

step.call(press.call([0x10]), [0x10])
stuck << 0x10
surface.clear_input
step.call
driver.frame(form, [[0x10, false], [0x10, true, driver.state(stuck)]], held: stuck)
surface.input(form)
input = step.call(press.call([0x57]), [0x57])
assert(input[:forward] == 0, 'Shift released and pressed again within one frame still counted as a lost release')
step.call(release.call([0x57]))
forget.call(0x10)

step.call(press.call([0xA2]), [0xA2])
surface.clear_input
step.call([], [0xA2])
input = step.call(press.call([0x52], [0xA2]), [0xA2, 0x52])
assert(!input[:fire] && input[:commands].empty?, 'Ctrl held through a respawn let Ctrl+R reload as well as reaching the host')
step.call(release.call([0x52]), [0xA2])
step.call(release.call([0xA2]))
step.call
input = step.call(tap.call(0xA2))
assert(input[:fire], 'Ctrl held through a respawn stayed blocked after its release')
puts 'PASS stuck keys: lost releases never block Ctrl, K, walking or the mouse; fresh Ctrl shortcuts and host Ctrl+Q/W still work'
