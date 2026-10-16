require_relative 'support/aim_v13'

[30, 60, 120, 250].each do |fps|
  input = DeathmatchAimV13::Input.new(target: true)
  input.frame(0, [0x27])
  caught = (1..fps).find do |n|
    input.frame(n.fdiv(fps), [0x27])
    input.total.between?(25.98, 26.3)
  end
  assert(caught, 'Could not acquire the target')
  time, heading = caught.fdiv(fps), input.total
  input.surface.present(input.engine.snapshot, '')
  input.frame(time + 0.299, [0x27])
  assert(input.total == heading, 'Brake ended before 300 ms')
  input.frame(time + 0.301, [0x27])
  assert(input.total > heading && input.total - heading < 0.2, 'Brake did not expire smoothly at 300 ms')
  previous = input.total
  input.surface.present(input.engine.snapshot, '')
  assert(input.frame(time + 0.311, [0x27]) > 0, 'The same target immediately rearmed the brake')
  assert(input.total > previous, 'Held direction did not continue')
end

turn = GameRoomDeathmatch::KeyboardTurn.new
query = ->(angle) { angle.between?(4, 7) ? 1 : angle.between?(9, 15) ? 2 : nil }
heading = turn.update(1, 0, 0, &query)
assert(heading == 5 && turn.update(1, 0.299, heading, &query) == 0, 'Initial-step acquisition did not brake')
heading += turn.update(1, 0.31, heading, &query)
assert(heading > 5, 'Initial-step brake never expired')
heading += turn.update(1, 0.36, heading, &query)
assert(heading.between?(9, 9.25), 'The next distinct target did not get its own brake')
assert(turn.update(1, 0.659, heading, &query) == 0, 'The next target lost its 300 ms pause')
assert(turn.update(1, 0.661, heading, &query) > 0, 'The next target did not release after its pause')
puts 'PASS 300 ms brake at 30/60/120/250 fps, initial-step acquisition, no same-target rearm and separate next-target pause'
