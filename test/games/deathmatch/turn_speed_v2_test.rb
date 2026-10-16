require_relative '../../support/deathmatch_keyboard'

STEP = GameRoomDeathmatch::KeyboardTurn::TURN_STEP

def expected_turn(elapsed)
  active = [elapsed - 0.08, 0].max
  ramp = [active, 0.25].min
  5 + 90 * ramp + 900 * ramp**2 + 540 * [active - 0.25, 0].max
end

[[0x4A, -1], [0x4C, 1], [0x25, -1], [0x27, 1]].each do |key, direction|
  [50, 60, 30, 144].each do |frequency|
    [0.08, 0.06, 0.08, 0.2].each do |duration|
      h = DeathmatchTurnSpeedCase.new
      h.frame(0, h.press(key), held: [key])
      (1...(duration * frequency).ceil).each { |index| h.frame(index.to_f / frequency, held: [key]) }
      h.frame(duration, [[key, false]])
      expected = direction * expected_turn(((duration * frequency).ceil - 1).to_f / frequency)
      assert((h.total - expected).abs < 1e-8, "Tap key=#{key}, #{duration}s at #{frequency}fps turned #{h.total} degrees, expected #{expected}")
      puts "MEASURE tap J: #{duration}s at #{frequency}fps => #{h.total} degrees" if key == 0x4A && frequency == 50 && duration == 0.08
    end
  end
end

[[0x4A, -1], [0x4C, 1], [0x25, -1], [0x27, 1]].each do |key, direction|
  [10, 20, 25, 30, 50, 60, 100, 144].each do |frequency|
    h = DeathmatchTurnSpeedCase.new
    steady_start = nil
    assert(h.frame(0, h.press(key), held: [key])[:aim] == direction * STEP, 'Held turn lost its immediate five-degree first step')
    (frequency * 2).times do |index|
      elapsed = (index + 1).to_f / frequency
      events = index.odd? ? [[key, :repeat, h.driver.state([key])]] : []
      input = h.frame(elapsed, events, held: [key])
      expected = direction * expected_turn(elapsed)
      assert((h.total - expected).abs < 1e-8,
        "Key #{key} at #{frequency} Hz / #{elapsed}s rotated #{h.total} degrees instead of #{expected}: repeat speed depends on UI ticks")
      assert(input[:aim].abs <= 540.0 / frequency + STEP, 'Held keyboard turn exceeded the bounded ramp')
      assert(h.take_input[:aim] == 0, 'A consumed held turn was applied twice')
      steady_start = h.total if index + 1 == frequency
    end
    assert((h.total - direction * expected_turn(2)).abs < 1e-8, 'Held turn diverged from the analytic ramp')
    assert(STEP == 5 && (h.total - steady_start - direction * 540).abs < 0.001, 'Held J/L did not settle at 540 degrees per second')
    puts "MEASURE hold L at #{frequency}fps: #{h.total} degrees in 2s including delay; #{h.total - steady_start} degrees in steady 1s" if key == 0x4C && frequency == 50
    assert(h.frame(2.01, [[key, false]])[:aim] == 0, 'Releasing a turn emitted another step')
    assert(h.frame(12)[:aim] == 0, 'Released keyboard turning drifted during idle time')
  end
end

h = DeathmatchTurnSpeedCase.new
key = 0x4C
h.frame(0, h.press(key), held: [key])
elapsed = 0.0
80.times do |index|
  elapsed += [0.013, 0.047, 0.021, 0.079][index % 4]
  h.frame(elapsed, held: [key])
  expected = expected_turn(elapsed)
  assert((h.total - expected).abs < 1e-8, 'Irregular UI updates discarded fractional repeat time')
end

h = DeathmatchTurnSpeedCase.new
h.frame(0, h.press(key), held: [key])
h.frame(10, held: [key], consume: false)
stalled = h.field.instance_variable_get(:@aim)
assert(stalled == GameRoomDeathmatch::KeyboardTurn::MAX_DELTA, "A long UI stall caught up #{stalled} degrees instead of a bounded turn")
h.take_input
assert(h.frame(10, held: [key])[:aim] == 0, 'A long stall left a repeat backlog for the next update')
before = h.total
50.times { |index| h.frame(10 + (index + 1) / 50.0, held: [key]) }
resumed = h.total - before
assert((resumed - 540).abs <= STEP, "Held turning did not resume its normal speed after a long stall: #{resumed}")

[[0x4A, -1], [0x4C, 1]].each do |held_key, direction|
  [0.125, 0.5, GameRoomDeathmatch::Engine::MAX_DT].each do |gap|
    h = DeathmatchTurnSpeedCase.new
    h.frame(0, h.press(held_key), held: [held_key])
    h.frame(0.2, held: [held_key])
    4.times do |index|
      elapsed = 0.2 + (index + 1) * gap
      h.frame(elapsed, held: [held_key])
      assert(((h.total - direction * expected_turn(elapsed) + 180) % 360 - 180).abs < 1e-8, "The per-frame cap throttled a #{gap}s gap")
    end
  end
end

[[0x4A, -1], [0x4C, 1], [0x25, -1], [0x27, 1]].each do |tap_key, degrees|
  h = DeathmatchTurnSpeedCase.new
  assert(h.frame(0, h.tap(tap_key))[:aim] == degrees * STEP, 'A short native tap changed its five-degree angle')
  assert(h.frame(10)[:aim] == 0, 'A released short tap left timed repeats behind')
  assert(h.frame(10.01, h.tap(tap_key))[:aim] == degrees * STEP, 'A new tap inherited an old repeat deadline')
end

[[0x55, [], -45], [0x4F, [], 45], [0x51, [], -90], [0x45, [], 90],
 [0x55, [0x10], -90], [0x4F, [0x10], 90]].each do |snap_key, modifiers, degrees|
  h = DeathmatchTurnSpeedCase.new
  keys = modifiers + [snap_key]
  assert(h.frame(0, h.press(snap_key, modifiers), held: keys)[:aim] == degrees, 'A larger turn changed its angle')
  inputs = 40.times.map do |index|
    h.frame((index + 1) / 20.0, [[snap_key, :repeat, h.driver.state(keys)]], held: keys)[:aim]
  end
  if [0x55, 0x4F].include?(snap_key)
    speed = 150 * 1.23
    expected = degrees * (2.0 * speed / degrees.abs + 0.000001).floor
    assert(inputs.all? { |aim| aim % degrees == 0 } && (inputs.sum - expected).abs <= degrees.abs,
      "Held U/O did not retain its original #{degrees}-degree repeat speed: #{inputs.sum} instead of about #{expected}")
    assert(h.frame(2.01, [[snap_key, false]])[:aim] == 0 && h.frame(4)[:aim] == 0, 'Released U/O kept turning')
  else
    assert(inputs.all?(&:zero?), 'A held Q/E turn started repeating')
  end
end

h = DeathmatchTurnSpeedCase.new
h.frame(0, h.press(key), held: [key], consume: false)
50.times { |index| h.frame((index + 1) / 50.0, held: [key], consume: false) }
assert((h.take_input[:aim] - expected_turn(1) % 360).abs < 1e-8, 'A delayed input consumer lost accumulated timed turning')
assert(h.take_input[:aim] == 0, 'Accumulated timed turning was consumed twice')

h = DeathmatchTurnSpeedCase.new
assert(h.frame(0, h.press(0x4C) + h.press(0x27), held: [0x4C, 0x27])[:aim] == STEP, 'Right-turn aliases doubled the initial turn')
assert(h.frame(0.02, held: [0x4C, 0x27])[:aim] == 0, 'Right-turn aliases bypassed the hold delay')
assert(h.frame(0.05, h.press(0x4A), held: [0x4C, 0x27, 0x4A])[:aim] == 0, 'Opposing turns did not cancel')
assert(h.frame(5, held: [0x4C, 0x27, 0x4A])[:aim] == 0, 'Opposing turns accumulated repeat debt')
assert(h.frame(5.01, [[0x4C, false], [0x27, false]], held: [0x4A])[:aim] == -STEP, 'An uncancelled direction inherited repeat debt')
assert(h.frame(5.02, [[0x4A, false]] + h.press(0x4C), held: [0x4C])[:aim] == STEP, 'Reversing direction lost its immediate step')
assert(h.frame(5.03, held: [0x4C])[:aim] == 0, 'Reversing direction reused the previous repeat deadline')
assert(h.frame(5.09, held: [0x4C])[:aim].abs < 1e-8, 'Reversing direction did not restart the hold delay')
assert((h.frame(5.22, held: [0x4C])[:aim] - expected_turn(0.2) + STEP).abs < 1e-8, 'Reversing direction did not start a new ramp')

[0x12, 0x5B, 0x5C].each do |modifier|
  h = DeathmatchTurnSpeedCase.new
  h.frame(0, h.press(key), held: [key])
  assert(h.frame(0.02, h.press(modifier), held: [modifier, key])[:aim] == 0, 'A forbidden modifier allowed timed turning')
  assert(h.frame(1, [[modifier, false]], held: [key])[:aim] == 0, 'Releasing a modifier reused a blocked turn key')
  assert(h.frame(2, held: [key])[:aim] == 0, 'Blocked turning resumed without a fresh press')
  h.frame(2.01, [[key, false]])
  assert(h.frame(2.02, h.press(key), held: [key])[:aim] == STEP, 'Fresh turning after a modifier caught up blocked time')
  h.frame(2.03, [[key, false]])
  assert(h.frame(2.04, h.tap(key, [modifier]))[:aim] == 0, 'A fully released modifier chord leaked a turn')
  assert(h.seen_commands.empty?, "A blocked modifier emitted commands: #{h.seen_commands.inspect}")
end

# Shift is deliberately different: reloading must preserve held rotation.
# Both physical Shift keys and the movement aliases are covered separately
# by reload_motion_test; keep the acceleration contract here too.
h = DeathmatchTurnSpeedCase.new
h.allowed_commands = ['reload']
h.frame(0, h.press(key), held: [key])
h.frame(0.2, held: [key])
input = h.frame(0.22, [[0x10, true, h.driver.state([0x10, key])]], held: [0x10, key])
assert(input[:aim] > 0, 'Holding Shift stopped the active turn ramp')
assert(h.frame(0.24, [[0x10, false]], held: [key])[:aim] > 0, 'Releasing Shift stopped the held turn')
assert(h.seen_commands == ['reload'], 'Shift release did not request exactly one reload')

h = DeathmatchTurnSpeedCase.new
input = h.frame(0, h.press(key, [0xA3]), held: [0xA3, key])
assert(input[:aim] == STEP && input[:fire], 'Ctrl firing stopped simultaneous keyboard turning')
assert(h.frame(0.06, held: [0xA3, key])[:aim] == 0, 'Ctrl firing bypassed the hold delay')
assert((h.frame(0.3, held: [0xA3, key])[:aim] - expected_turn(0.3) + STEP).abs < 1e-8, 'Ctrl firing changed the repeated turn speed')

h = DeathmatchTurnSpeedCase.new
h.frame(0, h.press(key), held: [key])
assert(h.frame(0.02, h.tap(0x09), held: [key])[:aim] == 0, 'Entering chat leaked timed turning')
assert(h.form.index == 1, 'Native Tab did not reach chat in the focus regression')
assert(h.frame(0.04, held: [key])[:aim] == 0, 'A held turn key escaped the chat input guard')
assert(h.frame(1, h.press(0x09, [0x10]), held: [0x10, 0x09, key])[:aim] == 0, 'Returning from chat caught up inactive turning')
assert(h.form.index == 0, 'Native Shift+Tab did not return to the field')
assert(h.frame(2, [[0x10, false], [0x09, false]], held: [key])[:aim] == 0, 'A chat-held turn key resumed without release')
h.frame(2.01, [[key, false]])
assert(h.frame(2.02, h.press(key), held: [key])[:aim] == STEP, 'Fresh turning after chat lost its five-degree first step')
h.form.show_game_room_help
assert(h.frame(3, h.press(key), held: [key])[:aim] == 0, 'Background help navigation turned the player')

h = DeathmatchTurnSpeedCase.new
h.frame(0, h.press(key), held: [key])
h.surface.deactivate_input
assert(h.frame(5, held: [key])[:aim] == 0, 'An inactive surface emitted timed turning')
h.surface.activate_input
assert(h.frame(6, held: [key])[:aim] == 0, 'Reactivation reused a held turn key')
h.frame(6.01, [[key, false]])
assert(h.frame(6.02, h.press(key), held: [key])[:aim] == STEP, 'Fresh turning after reactivation caught up inactive time')

if defined?(BinaryRulesLoad)
  path = File.join(BinaryRulesLoad::ROOT, 'lib/game_surfaces/deathmatch_surface.rb')
  assert(BinaryRulesLoad.instance_variable_get(:@loaded)[path], 'The binary test bypassed the production surface loader')
end
puts 'PASS native J/L/arrows: exact 5-degree taps through 80ms, 90-to-540 degree/second ramp at 10-144 Hz and gaps through Engine::MAX_DT, unchanged held U/O, jitter, bounded stalls and input guards'
