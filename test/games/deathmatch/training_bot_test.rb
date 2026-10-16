require_relative '../../../lib/deathmatch/training_bot'
require_relative '../../../lib/deathmatch/maps'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

def training_trial(seed:, obstacles: false)
  map = obstacles ? GameRoomDeathmatch::Maps.fetch('arena') : GameRoomDeathmatch::Maps::Map.new(
    {id: 'training_probe', name: 'Training probe', width: 40, height: 40,
      tile_runs: [['1', 1600]], doors: [], ambient: [], entities: [], warnings: []})
  engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: map, seed: seed)
  human, target = engine.players
  human.x, human.y = obstacles ? [14.0, 8.0] : [20.0, 20.0]
  target.x, target.y = obstacles ? [6.0, 8.0] : [20.0, 35.0]
  bot = GameRoomDeathmatch::TrainingBot.new(1, human_seats: [0], seed: seed)
  jumps = 0
  was_jumping = false
  xs, ys, health = [], [], engine.players.map(&:health)
  2000.times do |tick|
    # Keep the human's aim on the moving target, as in the manual exercise.
    human.angle = Math.atan2(target.x - human.x, target.y - human.y) * 180 / Math::PI
    previous = [target.x, target.y]
    input = bot.input(engine, 0.02)
    assert(input[:fire] == false, 'Training bot pulled the trigger')
    assert([:forward, :strafe, :turn].all? { |axis| input[axis].finite? && input[axis].abs <= 1.00000001 }, 'Invalid training input')
    jumps += 1 if target.jump_left > 0 && !was_jumping
    engine.step(0.02, inputs: {1 => input})
    was_jumping = target.jump_left > 0
    assert(engine.walkable?(target.x, target.y), 'Training bot entered a wall')
    assert(Math.hypot(target.x - previous[0], target.y - previous[1]) <= 0.13, 'Training bot bypassed normal movement speed')
    assert(engine.players.map(&:health) == health, 'Training bot caused damage')
    xs << target.x if tick > 500
    ys << target.y if tick > 500
  end
  assert(bot.target_seat == 0, 'Training bot failed to find the human')
  assert(jumps >= 3, 'Training bot did not jump occasionally')
  assert(xs.max - xs.min > 3 && ys.max - ys.min > 2, 'Training bot did not dodge around the human')
  assert(Math.hypot(target.x - human.x, target.y - human.y) < 10, 'Training bot failed to approach the human')
  engine.players.each do |player|
    assert(player.kills.zero? && player.deaths.zero?, 'Training caused a kill or death')
  end
  [xs, ys, jumps]
end

[2, 11, 57].each do |seed|
  [false, true].each { |obstacles| training_trial(seed: seed, obstacles: obstacles) }
end
assert(training_trial(seed: 2) == training_trial(seed: 2), 'Training bot is not deterministic for its seed and inputs')

engine = GameRoomDeathmatch::Engine.new(player_count: 4)
bot = GameRoomDeathmatch::TrainingBot.new(3, human_seats: [0, 1], seed: 1)
bot.input(engine, 0.02)
bot.input(engine, 0.02)
assert([0, 1].include?(bot.target_seat), 'Training bot selected another bot')
former = bot.target_seat
engine.players[former].health = 0
bot.input(engine, 0.02)
assert(bot.target_seat == 1 - former, 'Training bot kept chasing a dead human')
bot.human_seats = []
assert(bot.input(engine, 0.02).values == [0.0, 0.0, 0.0, false], 'Training bot moved without a human opponent')
bot.human_seats = [2]
engine.assign_teams([0, 0, 1, 1])
assert(bot.input(engine, 0.02).values == [0.0, 0.0, 0.0, false], 'Training bot pursued a teammate')
engine.assign_teams(nil)
bot.input(engine, 0.02)
assert(bot.target_seat == 2, 'Roster update did not allow a new human target')
engine.players[3].deaths += 1
assert(bot.input(engine, 0.02).values == [0.0, 0.0, 0.0, false], 'Respawn did not clear held input')
[-1, 0, nil, '0.1', Float::NAN, Float::INFINITY].each do |dt|
  assert(bot.input(engine, dt).values == [0.0, 0.0, 0.0, false], 'Invalid elapsed time produced movement')
end
puts 'PASS separate non-attacking training bot: open/obstructed routes, normal movement, sidesteps, jumps, repeatability, death, respawn, roster and team changes'
