require_relative 'support/bot_levels'
require_relative '../../../lib/deathmatch/audio'
require_relative '../../support/deathmatch_audio'

include GameRoomTest::Assertions
f = DeathmatchBotLevelsTest

def bot_duel(f, level, seeds)
  shots = hits = 0
  turns = []
  seeds.each do |seed|
    engine = f.arena
    bot = GameRoomDeathmatch::Bot.new(0, level: level, seed: seed)
    engine.inventories[0].clips = 100
    shooter, dummy = engine.players
    3000.times do |tick|
      engine.send(:damage, 1, 0, 1) if tick % 100 == 0
      shooter.x, shooter.y, dummy.x, dummy.y = 4.0, 2.0, 4.0, 20.0
      ammo, health = shooter.ammo, dummy.health
      input = bot.input(engine, 0.02)
      turns << input[:turn].abs
      engine.step(0.02, inputs: {0 => input})
      shots += 1 if shooter.ammo < ammo
      hits += 1 if dummy.health < health
    end
  end
  {shots: shots.fdiv(seeds.size), ratio: hits.fdiv(shots), turn: turns.max}
end

levels = GameRoomDeathmatch::BotLevels::VALUES - ['training']
assert(levels == %w[novice normal easy medium hard], "Five bot levels in order: #{levels}")
stats = levels.to_h { |level| [level, bot_duel(f, level, 1..40)] }
hard_ratio = stats['easy'][:ratio]
assert((stats['normal'][:ratio] / hard_ratio - 0.9).abs < 0.03, "Normal does not hit about 10% less than Hard: #{stats}")
assert((stats['novice'][:ratio] / hard_ratio - 0.6).abs < 0.03, "Easy does not hit about 40% less than Hard: #{stats}")
assert((stats['novice'][:shots] / stats['easy'][:shots] - 0.5).abs < 0.08, "Easy does not shoot half as often as Hard: #{stats}")
assert((stats['normal'][:shots] / stats['easy'][:shots]) > 0.95, "Normal changed the fire rate: #{stats}")
assert((stats['normal'][:turn] - 0.9).abs < 1e-9 && (stats['novice'][:turn] - 0.7).abs < 1e-9 && (stats['easy'][:turn] - 1.0).abs < 1e-9,
  "Following speed is not Hard, -10%, -30%: #{stats.transform_values { |s| s[:turn] }}")
puts 'BOT_LEVELS ' + JSON.generate(stats)

chase = f.arena
chase.players[1].y = 20.0
inputs = %w[novice normal easy].to_h do |level|
  bot = GameRoomDeathmatch::Bot.new(0, level: level, random: f::Rolls.new(0.0, 0.5))
  bot.input(chase, 0.02)
  [level, bot.input(chase, 0.02)[:forward]]
end
assert(inputs == {'novice' => 0.7, 'normal' => 0.9, 'easy' => 1.0}, "Chasing speed is not Hard, -10%, -30%: #{inputs}")

engine = GameRoomDeathmatch::Engine.new(player_count: 2)
engine.health_override(1, GameRoomDeathmatch::Bot.new(1, level: 'novice').health)
assert(engine.players[1].health == 200 && engine.players[0].health == 100, 'Easy bot does not start with 200 health')
engine.players[1].health = 0
engine.send(:respawn, 1)
assert(engine.players[1].health == 200, 'Easy bot respawned without 200 health')
engine.health_override(1, GameRoomDeathmatch::Bot.new(1, level: 'easy').health)
assert(engine.players[1].health == 100, 'Changing the level kept 200 health')
puts 'PASS five levels: Easy 200 HP, half fire rate, 30% slower and 40% less accurate; Normal 10% slower and less accurate'

[[5, 45], [9, 49], [10, 40], [39, 69], [40, 60], [99, 119], [100, 110], [130, 140]].each do |before, after|
  e = GameRoomDeathmatch::Engine.new(player_count: 2)
  e.configure_professions(%w[berserker soldier])
  e.players[0].health = before
  e.send(:kill_bonus, 0)
  assert(e.players[0].health == after, "Kill heal from #{before} gave #{e.players[0].health}, expected #{after}")
end
puts 'PASS Berserker kill heal: <10 +40, <40 +30, <100 +20, otherwise +10'

map = GameRoomDeathmatch::Maps.fetch('rtr_arena')
e = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
e.configure_professions(%w[berserker soldier])
p = e.players[0]
p.health = 30
item = e.presents.slots.first
item.x, item.y, item.kind, item.active = p.x, p.y, 1, true
e.step(0.01)
assert(p.health == 35, "Berserker health present gave #{p.health - 30}, expected 5")
puts 'PASS Berserker health present adds 5'

program = RadarProgramProbe.new
program.gain = 0.7
audio = GameRoomDeathmatch::Audio.new(program, clock: -> { 0.0 })
audio.load
beat = GameRoomDeathmatch::Engine.new(player_count: 2)
beat.configure_professions(%w[berserker soldier])
beat.players[0].health = 30
audio.update(beat.snapshot, viewer: 0, paused: false)
voice = program.sounds.find { |id, _, _| id == 'deathmatch_heartbeat_beat' }.last
assert((voice.volume - 0.77).abs < 1e-9, "Heartbeat is not 10% louder: #{voice.volume}")
program.gain = 1.0
audio.tick
assert((voice.volume - 1.1).abs < 1e-9, "Heartbeat at full gain is not 1.1: #{voice.volume}")
audio.close
puts 'PASS Berserker heartbeat is 10% louder'
