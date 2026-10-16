require_relative 'support/bot_levels'

include GameRoomTest::Assertions
f = DeathmatchBotLevelsTest

# Refreshed against the signed aim-access 247 installer, before TrainingBot.
# Its 3000 ordinary-bot inputs/snapshots match the current core exactly.
expected = '6034d786416c546570c6f6eb7e7bf08e50e6cbbf93be39632bbabebc1e3ea0c3'
actual = f.hard_trace(GameRoomDeathmatch::Bot)
assert(actual == expected, 'Hard inputs or engine snapshots differ from the balanced weapon baseline')
puts "HARD_IDENTITY sha256=#{actual}, 3000 inputs and engine snapshots including patrol/death/respawn"

passive_roll = f::Rolls.new(0.9)
passive = f.duel('easy', random: passive_roll)
assert(passive[:shots].zero? && passive_roll.calls.length == 1, 'Easy initiated fire or re-rolled during a continuous sighting')
hard = f.duel('hard')
assert(hard[:shots] > 0 && (passive[:distance] - hard[:distance]).abs < 0.03, 'Easy stopped at a different distance than Hard')
puts "PASSIVE_60S easy_shots=#{passive[:shots]}, hard_shots=#{hard[:shots]}, easy_distance=#{passive[:distance]}, hard_distance=#{hard[:distance]}"
approach = f.arena
approach.players[1].y = 7.0
easy = GameRoomDeathmatch::Bot.new(0, level: 'easy', random: f::Rolls.new(0.9))
100.times do
  approach.players[1].y -= 0.02
  input = easy.input(approach, 0.02)
  assert(input[:forward].zero? && input[:strafe].zero?, 'Easy fled from a player approaching inside stopping range')
  approach.step(0.02, inputs: {0 => input})
end
results = %w[easy medium hard].to_h { |level| [level, f.duel(level, retaliate: true, fixed_distance: true)] }
ratios = results.values.map { |result| result[:ratio] }
assert(ratios.each_cons(2).all? { |a, b| a < b }, "Hit ratios are not Easy < Medium < Hard: #{ratios}")
assert(results['medium'][:shots] > 0, 'Medium never shoots')
assert(f.duel('medium', fixed_distance: true)[:trace] == f.duel('medium', fixed_distance: true)[:trace], 'Same seed produced different inputs')
puts 'DUELS_60S ' + JSON.generate(results.transform_values { |result| result.reject { |key, _| key == :trace } })

{'medium' => 0.5, 'easy' => 1.2}.each do |level, delay|
  engine = f.arena
  engine.players[1].y = 7.0
  rolls = f::Rolls.new(0.0, 0.5)
  bot = GameRoomDeathmatch::Bot.new(0, level: level, random: rolls)
  frames = []
  100.times do |tick|
    input = bot.input(engine, 0.02)
    frames << tick * 0.02 if input[:fire]
    engine.step(0.02, inputs: {0 => input})
  end
  assert(frames.first && frames.first >= delay && frames.first < delay + 0.05, "#{level}: reaction delay #{frames.first}")
  engine.players[1].shield_left = 2.0
  bot.input(engine, 0.02)
  before = rolls.calls.length
  engine.players[1].shield_left = 0
  assert(!bot.input(engine, 0.02)[:fire] && rolls.calls.length == before + 1, 'A new sighting did not restart reaction and roll once')
end

engine = f.arena(3)
engine.players[1].y = 7
engine.players[2].x, engine.players[2].y = 6, 7
rolls = f::Rolls.new(0.9, 0.5)
bot = GameRoomDeathmatch::Bot.new(0, level: 'easy', random: rolls)
70.times { bot.input(engine, 0.02); engine.step(0.02) }
engine.send(:damage, 2, 0, 1)
assert(!bot.input(engine, 0.02)[:fire], 'Damage by another target allowed attacking an innocent target')
engine.send(:damage, 1, 0, 1)
assert(bot.input(engine, 0.02)[:fire], 'Damage from the visible target did not allow retaliation')
310.times { bot.input(engine, 0.02); engine.step(0.02) }
assert(!bot.input(engine, 0.02)[:fire], 'Retaliation did not expire after six seconds')
engine.players[0].health = 0
assert(bot.input(engine, 0.02).empty?, 'Dead bot emitted input')
engine.players[0].health = 100
bot.input(engine, 0.02)
assert(!bot.input(engine, 0.02)[:fire], 'Respawn reused prior reaction permission')

old_damage = f.arena
old_damage.send(:damage, 1, 0, 1)
7.times { old_damage.step(1.0) }
late = GameRoomDeathmatch::Bot.new(0, level: 'easy', random: f::Rolls.new(0.9))
100.times do
  assert(!late.input(old_damage, 0.02)[:fire], 'A new bot treated old damage as a fresh six-second permission')
  old_damage.step(0.02)
end

offset_engine = f.arena
offsets = f::Rolls.new(0.0, 0.0, 1.0, 0.5)
offset_bot = GameRoomDeathmatch::Bot.new(0, level: 'easy', random: offsets)
offset_bot.input(offset_engine, 0.02)
60.times { offset_bot.input(offset_engine, 0.02); offset_engine.step(0.02) }
assert(offset_bot.instance_variable_get(:@aim_offset) == -12.0, 'Easy negative aim bound changed')
calls = offsets.calls.length
29.times { offset_bot.input(offset_engine, 0.02); offset_engine.step(0.02) }
assert(offsets.calls.length == calls, 'Aim jitter was rerolled per frame instead of per burst')
2.times { offset_bot.input(offset_engine, 0.02); offset_engine.step(0.02) }
assert(offset_bot.instance_variable_get(:@aim_offset) == 12.0, 'Easy positive aim bound or 0.6-second reroll changed')

%w[easy medium].each do |level|
  [10, 0, 16].each do |weapon_id|
    engine = f.arena
    engine.players[1].y = 3.0
    engine.inventories[0].pickup(weapon_id)
    GameRoomDeathmatch::Weapons::DATA.length.times do
      break if engine.weapon(0).id == weapon_id
      engine.command(0, 'weapon_next')
    end
    bot = GameRoomDeathmatch::Bot.new(0, level: level, random: f::Rolls.new(0.0, 0.5))
    fire = []
    500.times do
      input = bot.input(engine, 0.02)
      fire << input[:fire]
      engine.step(0.02, inputs: {0 => input})
    end
    assert(fire.include?(true) && fire.include?(false), "#{level}: trigger never fired/released #{weapon_id}")
    assert(engine.players[1].health < 1_000_000, "#{level}: ordinary engine attack did no damage")
  end
end
puts 'PASS reaction, seeded offsets, continuous-sighting initiative, retaliation source/expiry, respawn and ordinary auto/semi/melee'
