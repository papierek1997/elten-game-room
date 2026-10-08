require_relative '../../../lib/deathmatch/engine'
require_relative '../../../lib/deathmatch/bot'
def assert(value, message); raise message unless value; end
engine = GameRoomDeathmatch::Engine.new(player_count: 3)
engine.configure_lives([3, 3, 0], [0, 0, 0])
assert(engine.players[2].health == 0 && !engine.command(2, 'fire'), 'Waiting entrant can fight')
3.times do |i|
  engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4, 4, 0
  engine.players[1].x, engine.players[1].y = 4, 8
  engine.players[1].health, engine.players[1].shield_left = 7, 0
  assert(engine.command(0, 'fire'), 'Lethal shot was refused')
  assert(engine.drain_kills == [{id: i + 1, killer: 0, victim: 1}], 'Lethal shot did not queue one sequential kill')
  7.times { engine.step(1) }
  engine.step(0.99)
  assert(engine.players[1].health == 0, 'Respawn happened before 8 seconds')
  engine.step(0.02)
  assert(engine.players[1].health == (i < 2 ? 100 : 0), 'Lives did not gate respawn')
  engine.step(0.1)
end
20.times { engine.step(1, inputs: {1 => {forward: 1, fire: true}, 2 => {forward: 1, fire: true}}) }
assert(engine.players[1..2].all? { |p| p.health == 0 }, 'Out/waiting player respawned')
assert(!engine.command(1, 'jump') && !engine.aim(1, 45), 'Out player accepts input')
assert(GameRoomDeathmatch::Engine.target_on_radar(engine.snapshot['p'], 0).nil?, 'Radar detects out players')
assert(GameRoomDeathmatch::Engine.target_in_aim(engine.players, 0).nil?, 'Combat targets out players')
bot = GameRoomDeathmatch::Bot.new(0)
assert(bot.input(engine, 0.1)[:fire] != true, 'Bot attacks eliminated opponents')
assert(GameRoomDeathmatch::Bot.new(1).input(engine, 0.1)[:fire] != true, 'Eliminated bot fires')
puts 'PASS v10 real engine: 8s respawn, third-death elimination, waiting entrant, combat/radar/bot exclusions'
