require_relative 'support/aim_v13'

expected = {0.1 => 1.0, 0.15 => 4.0, 0.2 => 10.6, 0.25 => 18.9, 0.3 => 29.2,
  0.4 => 55.1, 0.5 => 88.5, 0.7 => 175.0, 1.0 => 312.7}
[30, 60, 250].each do |fps|
  input = DeathmatchAimV13::Input.new
  assert(input.frame(0, [0x4C]) == 1.0, 'Initial held press must be exactly one degree')
  times = ((1..fps).map { |n| n.to_f / fps } + expected.keys).uniq.sort
  times.each do |time|
    input.frame(time, [0x4C])
    next unless expected.key?(time)
    assert((input.total - expected[time]).abs <= 0.5, "#{fps} fps at #{time}: #{input.total}, expected #{expected[time]}")
  end
  stopped = input.total
  input.frame(1.01)
  input.frame(2)
  assert(input.total == stopped, 'Released curve replayed its backlog')
  assert(input.frame(2.01, [0x4A]) == -1.0, 'New press did not reset acceleration')
  assert(input.frame(2.02, [0x4C]) == 1.0, 'Direction reversal did not reset acceleration')
  input = DeathmatchAimV13::Input.new
  input.frame(0, [0x4C])
  times.reject { |time| time > 0.4 && time < 0.5 }.each do |time|
    input.frame(time, [0x4C])
    next unless expected.key?(time)
    assert((input.total - expected[time]).abs <= 0.5, "#{fps} fps with a 0.1s stall at #{time}: #{input.total}")
  end
end
input = DeathmatchAimV13::Input.new
input.frame(0, [0x27])
input.frame(0.4, [0x27])
input.frame(0.5, [0x27])
assert((input.total - 88.5).abs <= 0.5, 'A 0.1 second stall used frame-dependent speed or dropped catch-up')
assert(input.frame(100, [0x27]).abs <= 720, 'Long stall produced unbounded catch-up')
input.frame(100.01)
assert(input.frame(100.02, [0x25]) == -1, 'Arrow key tap changed')
input.frame(100.03)
[[0x55, -45], [0x4F, 45], [0x51, -90], [0x45, 90]].each_with_index do |(key, value), index|
  assert(input.frame(101 + index, [key]) == value, 'Snap turn was accelerated')
  input.frame(101.1 + index)
end
input.frame(106, [0x4C])
input.surface.clear_input
assert(input.frame(107, [0x4C]) == 0, 'Input clearing replayed a held key')
input.frame(108)
assert(input.frame(109, [0x4C]) == 1, 'Release after clearing did not rearm the key')
assert(GameRoomDeathmatch::Preferences.label('turn_left') == 'Turn left by 1 degree', 'Left preference describes the obsolete tap')
assert(GameRoomDeathmatch::Preferences.label('turn_right') == 'Turn right by 1 degree', 'Right preference describes the obsolete tap')
tips = input.surface.instance_variable_get(:@default_tips)
assert(tips.include?('J: turn left by 1 degree.') && tips.include?('Right arrow: turn right by 1 degree.'), 'Field tips describe the obsolete tap')
puts 'PASS v13 analytic curve at 30/60/250 fps, stall bound, release/reversal, arrows/snaps and input clearing'
