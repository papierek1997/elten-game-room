require_relative '../../support/deathmatch_keyboard'

[0x10, 0xA0, 0xA1].product([0x25, 0x27, 0x57, 0x44]).each do |shift, motion|
  h = DeathmatchTurnSpeedCase.new
  h.allowed_commands = ['reload']
  h.surface.apply_preferences('aim_assist' => false)
  h.frame(0, h.press(motion), held: [motion])
  before = h.frame(0.2, held: [motion])
  held = [motion, shift, 0x10].uniq
  during = h.frame(0.22, [[shift, true, h.driver.state(held)]], held: held)
  repeat = h.frame(0.24, [[motion, :repeat, h.driver.state(held)]], held: held)
  released = h.frame(0.26, [[shift, false]], held: [motion])
  after = h.frame(0.28, held: [motion])
  key = [0x25, 0x27].include?(motion) ? :aim : motion == 0x57 ? :forward : :strafe
  [during, repeat, released, after].each do |input|
    assert(input[key] * before[key] > 0, "Shift #{shift} stopped motion #{motion}: #{input}")
  end
  assert(h.seen_commands == ['reload'], 'Shift must request exactly one reload')
  assert(during[:aim].abs < 10 && after[:aim].abs < 10, 'Reload restarted the initial step or replayed a backlog')
  h.frame(0.3, [[motion, false]])
  assert(h.frame(0.4)[:aim] == 0, 'Motion continued after releasing its own key')
end

# Shift shortcuts, leaving the field and real modifier shortcuts still clear
# old input. Reload must not turn Shift+S into walking backwards.
h = DeathmatchTurnSpeedCase.new
h.allowed_commands = ['reload']
h.frame(0, h.press(0x10), held: [0x10])
input = h.frame(0.1, h.press(0x53, [0x10]), held: [0x10, 0x53])
assert(input[:forward] == 0 && input[:commands].empty?, 'Shift+S moved or reloaded')
assert(h.frame(0.2, [[0x10, false]], held: [0x53])[:forward] == 0, 'Shortcut key resumed as movement before release')
h.frame(0.3, [[0x53, false]])
assert(h.frame(0.4, h.press(0x53), held: [0x53])[:forward] == -1, 'Fresh movement after a shortcut failed')
h.surface.clear_input
assert(h.frame(0.5, held: [0x53])[:forward] == 0, 'Clear/focus replayed old movement')
puts 'PASS reload with both Shift keys preserves held turning and walking, including native autorepeat; chords and focus remain isolated'
