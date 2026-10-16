require_relative '../../support/deathmatch_keyboard'
GameRoomTestLocalization.use_language('en') if defined?(BinaryRulesLoad)

[[45, 0, 90], [0, 270, 90], [90, 0, 180], [359.8, 270, 90], [0.5, 270, 90],
 [359.5, 270, 90], [89.5, 0, 180], [90.5, 0, 180], [0.51, 0, 90],
 [359.49, 270, 0], [89.49, 0, 90], [90.51, 90, 180], [180, 90, 270], [270, 180, 0]].each do |heading, left, right|
  [[0x51, left], [0x45, right]].each do |key, target|
    h = DeathmatchTurnSpeedCase.new(heading: heading)
    SpeechOutput.reset
    input = h.frame(0, h.tap(key))
    actual = h.engine.players[0].angle
    assert(((actual - target + 180) % 360 - 180).abs < 0.000001, "Cardinal key=#{key} from #{heading} landed at #{actual}, expected #{target}")
    assert(input[:aim].abs <= 360, 'A cardinal snap exceeded the relative aim limit')
    label = {0 => 'North.', 90 => 'East.', 180 => 'South.', 270 => 'West.'}.fetch(target)
    assert(SpeechOutput.calls.map(&:first) == [label], 'Cardinal snap lost its compass announcement')
  end
end

[[0x51, [0, 270]], [0x45, [90, 180]]].each do |key, targets|
  h = DeathmatchTurnSpeedCase.new(heading: 45, viewer: 1)
  SpeechOutput.reset
  h.frame(0, h.tap(key))
  assert(h.engine.players[1].angle == targets[0], 'First guest snap did not use the snapshot')
  h.frame(0.04)
  h.frame(0.08, h.tap(key))
  assert(h.engine.players[1].angle == targets[1], 'Fast second guest snap reused the stale snapshot instead of predicted aim')
end

h = DeathmatchTurnSpeedCase.new(heading: 45)
h.frame(0, h.tap(0x51), consume: false)
h.frame(0.04, consume: false)
h.frame(0.08, h.tap(0x51), consume: false)
assert(h.take_input[:aim] == -135 && h.engine.players[0].angle == 270, 'Unconsumed Q,Q did not accumulate cardinal deltas')

h = DeathmatchTurnSpeedCase.new(heading: 45)
h.frame(0, h.tap(0x51))
h.frame(0.04)
snapshot = h.engine.snapshot
snapshot['p'][0][2] = 200
snapshot['p'][0][9] += 1
h.surface.present(snapshot, '')
assert(h.frame(0.08, h.tap(0x51))[:aim] == -20, 'A new life reused the previous predicted cardinal')

h = DeathmatchTurnSpeedCase.new(heading: 45)
h.frame(0, h.tap(0x51))
h.frame(0.04)
assert(h.frame(1.5, h.tap(0x51))[:aim] == -45, 'Expired heading prediction did not return to the snapshot')
h.frame(1.6)
h.surface.clear_input
assert(h.frame(1.7, h.tap(0x51))[:aim] == -45, 'clear_input kept the predicted cardinal')

h = DeathmatchTurnSpeedCase.new(heading: 45)
h.frame(0, h.tap(0x4C))
h.frame(0.04)
assert(h.frame(0.08, h.tap(0x45))[:aim] == 40, 'Cardinal snap ignored the preceding five-degree turn')

[[0x4C, 0x51, 0], [0x4C, 0x45, 90], [0x4F, 0x51, 0], [0x4F, 0x45, 180]].each do |held, snap, target|
  h = DeathmatchTurnSpeedCase.new
  h.frame(0, h.press(held), held: [held])
  h.frame(0.25, h.tap(snap), held: [held])
  assert(h.engine.players[0].angle == target, "Cardinal #{snap} did not include the current frame's held turn #{held}")
end

preferences = GameRoomDeathmatch::Preferences
assert(preferences.label('quarter_left') == 'Turn to the previous cardinal direction (anticlockwise)', 'Ctrl+P left cardinal label is outdated')
assert(preferences.label('quarter_right') == 'Turn to the next cardinal direction (clockwise)', 'Ctrl+P right cardinal label is outdated')
h.surface.apply_preferences({'keys' => {'snap_left' => [0x54], 'quarter_right' => [0x59]}})
tips = h.field.instance_variable_get(:@customtips)
assert(tips.include?('Shift+T: Turn left by 90 degrees.'), 'Remapped Shift+U tip no longer describes a relative 90-degree turn')
assert(tips.include?('Y: Turn to the next cardinal direction (clockwise).'), 'Remapped cardinal tip still describes a relative turn')
puts 'PASS absolute Q/E: cardinals, half-degree tolerance, wrap, guest prediction, life/expiry/clear, unconsumed deltas, labels and relative Shift tips'
