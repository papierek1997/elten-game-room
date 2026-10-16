require_relative 'support/aim_v13'

# Use the native form and the real engine's hit test, not a fixed timer mock.
[30, 60, 120].product(%i[movement death range]).each do |fps, reason|
  input = DeathmatchAimV13::Input.new(target: true)
  input.frame(0, [0x4C])
  caught = (1..fps).find do |n|
    input.frame(n.to_f / fps, [0x4C])
    input.total.between?(25.98, 26.3)
  end
  assert(caught, 'Fixture did not acquire the target')
  time, heading = caught.to_f / fps, input.total
  input.surface.present(input.engine.snapshot, '')
  assert(input.frame(time + 0.01, [0x4C]).zero?, 'Valid target did not hold the brake')
  case reason
  when :movement then input.engine.players[1].x += 3
  when :death then input.engine.players[1].health = 0
  when :range then input.engine.players[1].y += 100
  end
  input.surface.present(input.engine.snapshot, '')
  delta = input.frame(time + 0.02, [0x4C])
  assert(delta.positive? && delta < 2, "#{fps}fps/#{reason}: target loss left a stale brake or a catch-up jump: #{delta}")
  assert(input.total > heading, 'Target loss did not resume the held direction')
  input.frame(time + 0.03)
  before = input.total
  input.frame(time + 1)
  assert(input.total == before, 'Release allowed an old brake to resume turning')
end

turn = GameRoomDeathmatch::KeyboardTurn.new
target = 1
query = ->(angle) { angle.between?(10, 30) ? target : nil }
heading = turn.update(1, 0, 0, &query)
heading += turn.update(1, 0.15, heading, &query)
assert(heading.between?(10, 10.25), 'Pure fixture did not brake')
assert(turn.update(1, 0.16, heading, &query).zero?, 'Valid brake moved')
assert(turn.update(1, 0.16, heading, &query).zero?, 'Repeated timestamp moved')
target = nil
delta = turn.update(1, 0.17, heading, &query)
assert((delta - 0.99).abs < 1e-8, 'Early release accumulated the whole brake interval')
heading += delta
assert(turn.update(-1, 0.18, heading, &query) == -5, 'Reversal inherited a brake')
turn.reset
assert(turn.update(0, 2, heading, &query).zero?, 'Reset resumed turning')

[nil, false].each do |assist|
  turn = GameRoomDeathmatch::KeyboardTurn.new
  heading = turn.update(1, 0, 0, &query)
  target = 1
  heading += turn.update(1, 0.2, heading, &query)
  turn.assist = false if assist == false
  delta = assist.nil? ? turn.update(1, 0.21, heading) : turn.update(1, 0.21, heading, &query)
  assert(delta.positive?, 'Unavailable/disabled targeting retained a brake')
end
puts 'PASS brake expires on target loss: native movement, death and range at 30/60/120fps; no debt, duplicate time, release, reversal, reset or disabled-assist hold'
