require_relative 'support/aim_v13'

[30, 60, 250].each do |fps|
  input = DeathmatchAimV13::Input.new(target: true)
  input.frame(0, [0x4C])
  braking_at = nil
  (1..fps).each do |frame|
    time = frame.to_f / fps
    delta = input.frame(time, [0x4C])
    if input.engine.players[0].angle >= 25.98 && input.engine.players[0].angle <= 26.3
      braking_at = time
      break
    end
  end
  assert(braking_at, "#{fps} fps skipped the first hitbox while turning")
  heading = input.total
  assert(GameRoomDeathmatch::Engine.target_in_aim(input.engine.players, 0, map: input.engine.map) == 1, 'Brake stopped outside the hittable ray')
  input.frame(braking_at + 0.194, [0x4C])
  assert(input.total == heading, 'Keyboard moved before the 0.195 second brake expired')
  input.frame(braking_at + 0.245, [0x4C])
  assert((input.total - heading - (90 * 0.05 + 369 * 0.05**2)).abs < 0.001, 'Resume did not restart at 90 degrees/s')
  input.frame(braking_at + 0.265, [0x4C])
  assert(input.total > heading + 8.0, 'Still being inside the same target rearmed the brake')
end
input = DeathmatchAimV13::Input.new(target: true)
input.frame(0, [0x4C])
input.frame(0.2, [0x4C])
input.frame(0.3, [0x4C])
assert(input.total.between?(25.98, 26.3), 'A 0.1 second stall skipped the lock')
heading = input.total
assert(input.frame(0.35, [0x4C], mouse: 17.0) == 17.0, 'Keyboard brake clamped relative mouse motion')
input.frame(0.36, [], mouse: 0.0)
assert(input.frame(0.37, [0x4C]) == 1.0, 'Release did not clear braking')
input = DeathmatchAimV13::Input.new(target: true, teams: [0, 0])
input.frame(0, [0x4C])
input.frame(0.3, [0x4C])
assert((input.total - 29.156).abs < 0.001, 'An ally activated the brake')
input = DeathmatchAimV13::Input.new(target: true)
input.engine.players[1].health = 0
input.surface.present(input.engine.snapshot, '')
input.frame(0, [0x4C])
input.frame(0.3, [0x4C])
assert((input.total - 29.156).abs < 0.001, 'A dead target activated the brake')
puts 'PASS v13 native field brake: sampled crossing, 195ms pause, slow resume, identity, stall, mouse, release and invalid targets'

turn = GameRoomDeathmatch::KeyboardTurn.new
query = ->(heading) { heading.between?(10, 15) ? 1 : heading.between?(18, 22) ? 2 : nil }
heading = turn.update(1, 0, 0, &query)
heading += turn.update(1, 0.3, heading, &query)
assert(heading.between?(10, 10.25), 'First target did not brake')
heading += turn.update(1, 0.65, heading, &query)
assert(heading.between?(18, 18.25), 'A different target did not brake immediately after leaving the first')
assert(turn.update(1, 0.79, heading, &query) == 0, 'Second target did not get its own brake deadline')
turn.update(0, 0.8, heading, &query)
assert(turn.update(-1, 0.81, heading, &query) == -1, 'Reversal/release inherited the old brake')
turn = GameRoomDeathmatch::KeyboardTurn.new
target = 1
query = ->(angle) { angle.between?(10, 30) ? target : nil }
heading = turn.update(1, 0, 0, &query)
heading += turn.update(1, 0.3, heading, &query)
target = 2
assert(turn.update(1, 0.5, heading, &query) == 0, 'A different target entering the same heading was not braked')
input = DeathmatchAimV13::Input.new(target: true)
input.frame(0, [0x4C])
input.frame(0.3, [0x4C])
input.surface.deactivate_input
assert(input.frame(0.4, [0x4C]) == 0, 'Inactive/background input kept turning during a brake')
input.surface.activate_input
assert(input.frame(0.5, [0x4C]) == 0, 'Held key replayed after returning to the field')
input.frame(0.6)
assert(input.frame(0.61, [0x4C]) == 1, 'Fresh press after background did not reset')
puts 'PASS v13 different-target rearm, direction change and background/return reset'
