require_relative '../../support/deathmatch_keyboard'

probe = DeathmatchTurnSpeedCase.new
host = EltenTestHost.root
%i[key_pressed? key_held? key_released? key_first_pressed? keyboard_modifier_held_when_pressed?].each do |name|
  method = probe.field.method(name)
  path, line = method.source_location
  assert(File.expand_path(path) == File.join(host, 'src/ui/input.rb'), "#{name} was replaced with a test mock")
  puts "HOST API #{name}: #{path}:#{line} #{method.parameters.inspect}"
end
state_path, state_line = EltenAPI::KeyboardState.method(:update).source_location
assert(File.expand_path(state_path) == File.join(host, 'src/eapi/keyboard.rb'), 'The Shift regression replaced native KeyboardState')
puts "HOST KeyboardState.update: #{state_path}:#{state_line}"

failures = []
[0x10, 0xA0, 0xA1].each do |shift|
  h = DeathmatchTurnSpeedCase.new
  h.allowed_commands = ['reload']
  h.frame(0, h.press(0x57), held: [0x57])
  h.frame(0.5, h.press(shift), held: [shift, 0x57])
  assert(EltenAPI::KeyboardState.first_pressed?(shift), 'The reproduction did not start a fresh Shift press')
  h.frame(0.54, [[0x57, :repeat, h.driver.state([0x57, shift])]], held: [0x57, shift])
  assert(EltenAPI::KeyboardState.pressed?(0x57) && !EltenAPI::KeyboardState.first_pressed?(0x57),
    'The host did not distinguish a native movement repeat from a fresh chord')
  assert(h.field.send(:key_pressed?, 0x57, repeat: false) && !h.field.send(:key_first_pressed?, 0x57),
    'The real control API did not expose the native repeat that used to cancel Shift')
  first = h.frame(0.58, [[shift, false]], held: [0x57])[:commands]
  second = h.frame(0.7, h.tap(shift), held: [0x57])[:commands]
  puts "Shift #{shift} while W repeats: first=#{first.inspect}, second=#{second.inspect}"
  failures << "Shift #{shift} needed two presses during native W repeat" unless first == ['reload'] && second == ['reload']
end

[0x10, 0xA0, 0xA1].each do |shift|
  h = DeathmatchTurnSpeedCase.new
  h.allowed_commands = ['reload']
  h.frame(0, h.press(shift), held: [shift])
  h.surface.clear_input
  h.frame(0.1, held: [shift])
  h.frame(0.5, [[shift, false]] + h.press(shift), held: [shift])
  assert(!EltenAPI::KeyboardState.pressed?(shift) && EltenAPI::KeyboardState.released?(shift),
    'The host did not reproduce a release/repress coalesced into one frame')
  commands = h.frame(0.58, [[shift, false]])[:commands]
  puts "Shift #{shift} after clear_input and coalesced release/repress: #{commands.inspect}"
  failures << "Shift #{shift} lost the first fresh press after clear_input" unless commands == ['reload']
end

[0x55, 0x4F, 0x53, 0x48, 0xA2, 0xA3, 0x11].each do |key|
  h = DeathmatchTurnSpeedCase.new
  h.allowed_commands = ['reload']
  h.frame(0, h.tap(key, [0x10]))
  h.frame(0.1)
  failures << "Shift chord #{key} reloaded" unless h.seen_commands.empty?
end

[0x11, 0xA2, 0xA3].each do |control|
  h = DeathmatchTurnSpeedCase.new
  h.allowed_commands = ['reload']
  h.frame(0, h.press(control), held: [control])
  h.frame(0.1, h.press(0x10, [control]), held: [control, 0x10])
  h.frame(0.2, [[0x10, false]], held: [control])
  failures << "Held Ctrl #{control} with Shift reloaded" unless h.seen_commands.empty?
end

[0x10, 0xA0, 0xA1].each do |shift|
  h = DeathmatchTurnSpeedCase.new
  h.allowed_commands = ['reload']
  h.frame(0, h.press(shift), held: [shift])
  h.frame(0.3, [[shift, :repeat, h.driver.state([shift])]], held: [shift])
  h.frame(0.6, [[shift, :repeat, h.driver.state([shift])]], held: [shift])
  assert(h.seen_commands.empty?, 'Held Shift reloaded before release')
  h.frame(0.7, [[shift, false]])
  assert(h.seen_commands == ['reload'], 'Native Shift autorepeat produced more than one reload')
  h.frame(0.8, h.tap(shift))
  assert(h.seen_commands == ['reload', 'reload'], 'A short Shift tap after a held release was lost')

  h.frame(1, h.press(shift), held: [shift])
  h.surface.clear_input
  h.frame(1.1, [[shift, false]])
  assert(h.seen_commands.size == 2, 'clear_input let the old Shift release reload')
  h.frame(1.2, h.tap(shift))
  assert(h.seen_commands.size == 3, 'First Shift tap after clear_input did not reload')
end

[0x01, 0x02, 0x04, 0x14, 0x90, 0x91].each do |neutral|
  h = DeathmatchTurnSpeedCase.new
  h.allowed_commands = ['reload']
  h.frame(0, h.press(0xA0), held: [0xA0])
  h.frame(0.04, h.tap(neutral), held: [0xA0])
  h.frame(0.08, [[0xA0, false]])
  assert(h.seen_commands == ['reload'], "Mouse/toggle key #{neutral} swallowed a Shift reload")
end

[0x55, 0x4F, 0x53, 0x48].each do |key|
  h = DeathmatchTurnSpeedCase.new
  h.allowed_commands = ['reload']
  h.frame(0, h.press(0x10), held: [0x10])
  h.frame(0.04, h.press(key, [0x10]), held: [0x10, key])
  h.frame(0.3, [[key, :repeat, h.driver.state([0x10, key])]], held: [0x10, key])
  h.frame(0.4, [[key, false]], held: [0x10])
  h.frame(0.5, [[0x10, false]])
  assert(h.seen_commands.empty?, "Held Shift chord #{key} reloaded on release")
end

assert(failures.empty?, failures.join('; '))
puts 'PASS Shift first reload: native repeats, clear/focus release/repress, Shift chords and held Ctrl'
