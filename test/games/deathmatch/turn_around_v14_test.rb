require_relative '../../support/deathmatch_keyboard'
GameRoomTestLocalization.use_language('en') if defined?(BinaryRulesLoad)

[[1, 181], [50, 230], [181, 1], [270, 90], [359.5, 179.5]].each do |heading, target|
  h = DeathmatchTurnSpeedCase.new(heading: heading)
  SpeechOutput.reset
  input = h.frame(0, h.tap(0xBC))
  actual = h.engine.players[0].angle
  assert(((actual - target + 180) % 360 - 180).abs < 0.000001, "Comma from #{heading} landed at #{actual}, expected #{target}")
  assert(input[:aim].abs == 180, "Comma did not request exactly 180 degrees: #{input[:aim]}")
  assert(SpeechOutput.calls.length == 1, 'Turning around lost its compass announcement')
end

h = DeathmatchTurnSpeedCase.new(heading: 1)
h.frame(0, h.tap(0xBC))
h.frame(0.04)
h.frame(0.08, h.tap(0xBC))
assert((h.engine.players[0].angle - 1).abs < 0.000001, "Two commas did not return to the start: #{h.engine.players[0].angle}")

h = DeathmatchTurnSpeedCase.new(heading: 50)
h.frame(0, h.press(0xBC), held: [0xBC])
5.times { |index| h.frame(0.1 * (index + 1), held: [0xBC]) }
assert((h.engine.players[0].angle - 230).abs < 0.000001, "Holding the comma repeated the turn: #{h.engine.players[0].angle}")
puts 'PASS comma turns exactly 180 degrees once per press and announces the new direction'
