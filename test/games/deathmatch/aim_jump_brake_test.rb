if ARGV.first
  ENV['ELTEN_TEST_NATIVE_UI'] = '1'
  require_relative '../../support/binary_rules_load'
end
require_relative 'support/aim_v13'

def acquire_jump_brake(fps:, direction: 1, approximate: false)
  input = DeathmatchAimV13::Input.new(target: true, angle: 30.0 * direction)
  # Keep both the left- and right-hand target inside the open test map.
  input.engine.players.each { |player| player.x += 16; player.y += 16 }
  input.surface.present(input.engine.snapshot, '')
  input.surface.aim_approximate = approximate
  key = direction == 1 ? 0x27 : 0x25
  input.frame(0, [key])
  caught = (1..fps).find do |n|
    input.frame(n.fdiv(fps), [key])
    input.field.instance_variable_get(:@keyboard_turn).instance_variable_get(:@braking)
  end
  assert(caught, 'Fixture did not acquire a target')
  input.surface.present(input.engine.snapshot, '')
  assert(GameRoomDeathmatch::Engine.target_in_aim(input.engine.players, 0, map: input.engine.map) == 1,
    'Fixture stopped outside the firing ray')
  [input, caught.fdiv(fps), key]
end

[30, 60, 120, 250].product([1, -1], [false, true]).each do |fps, direction, approximate|
  input, time, key = acquire_jump_brake(fps: fps, direction: direction, approximate: approximate)
  heading = input.total
  assert(input.frame(time + 0.05, [key]).zero?, 'Ground target did not retain the brake')
  input.engine.players[1].jump_left = 0.6
  input.surface.present(input.engine.snapshot, '')
  [0.06, 0.15, 0.299].each do |delay|
    assert(input.frame(time + delay, [key]).zero?, "#{fps}fps/#{direction}/#{approximate}: jump released the existing brake")
    assert(input.total == heading, 'Retaining a jumping target turned towards it')
  end
  assert(GameRoomDeathmatch::Engine.target_in_aim(input.engine.players, 0, map: input.engine.map).nil?,
    'Keeping the brake made a jumping opponent hittable')
  assert(GameRoomDeathmatch::AimAssist.target(input.engine.snapshot['p'], 0, map: input.engine.map).nil?,
    'Keeping the brake enabled the exact hit cue while jumping')
  assert(GameRoomDeathmatch::Engine.radar_targets(input.engine.players, 0, map: input.engine.map) == {1 => :front},
    'Jumping opponent disappeared from ordinary radar')
  delta = input.frame(time + 0.301, [key])
  assert(delta * direction > 0 && delta.abs < 0.2, 'Jump extended the deadline or caused catch-up rotation')
  input.surface.present(input.engine.snapshot, '')
  assert(input.frame(time + 0.31, [key]) * direction > 0, 'The jumping target immediately rearmed the brake')
  input.engine.players[1].jump_left = 0
  input.surface.present(input.engine.snapshot, '')
  assert(GameRoomDeathmatch::Engine.target_in_aim(input.engine.players, 0, map: input.engine.map) == 1,
    'Fixture left the target before landing')
  assert(input.frame(time + 0.32, [key]) * direction > 0, 'Landing restarted the brake for the same target')
end
puts 'PASS jumping target retains only the original 300 ms brake at 30/60/120/250 fps, both directions, exact/rounded views; shots, radar and landing unchanged'

%i[movement death range wall].each do |reason|
  input, time, key = acquire_jump_brake(fps: 60)
  input.engine.players[1].jump_left = 0.6
  input.surface.present(input.engine.snapshot, '')
  assert(input.frame(time + 0.05, [key]).zero?, 'Fixture did not retain the jumping target')
  case reason
  when :movement then input.engine.players[1].x += 3
  when :death then input.engine.players[1].health = 0
  when :range then input.engine.players[1].y += 100
  when :wall
    input.engine.players[0].x, input.engine.players[0].y, input.engine.players[0].angle = 8, 8, 90
    input.engine.players[1].x, input.engine.players[1].y = 12, 8
    assert(GameRoomDeathmatch::Engine.target_in_aim(input.engine.players, 0, map: input.engine.map, retain_jumping_target: 1) == 1,
      'Wall fixture is not aligned with the target')
    input.surface.aim_map = GameRoomDeathmatch::Maps.fetch('arena')
  end
  input.surface.present(input.engine.snapshot, '')
  delta = input.frame(time + 0.06, [key])
  assert(delta > 0 && delta < 2, "#{reason}: jumping target retained an invalid brake")
end

input = DeathmatchAimV13::Input.new(target: true)
input.engine.players[1].jump_left = 0.6
input.surface.present(input.engine.snapshot, '')
input.frame(0, [0x27])
input.frame(0.3, [0x27])
assert(input.total > 60, 'An already jumping opponent acquired a new brake')

input, time, key = acquire_jump_brake(fps: 60)
input.engine.players[1].jump_left = 0.6
input.surface.present(input.engine.snapshot, '')
assert(input.frame(time + 0.05, [key]).zero?, 'Fixture did not retain a jump before release')
input.frame(time + 0.06)
heading = input.total
input.frame(time + 0.07)
assert(input.total == heading, 'Releasing the arrow resumed old rotation')
assert(input.frame(time + 0.08, [key]) == 5, 'A new press could not leave a jumping opponent')
assert(input.frame(time + 0.09, [0x25]) == -5, 'Changing direction inherited the jumping-target brake')
puts 'PASS movement, death, range and walls still release early; no initial jump acquisition; release, fresh press and reversal remain responsive'
