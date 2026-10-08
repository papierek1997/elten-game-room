require_relative '../../../../lib/deathmatch/bot'
require_relative '../../../../lib/deathmatch/maps'
require_relative '../../../support/assertions'
require 'digest'
require 'json'

module DeathmatchBotLevelsTest
  extend GameRoomTest::Assertions
  extend self

  class Rolls
    attr_reader :calls
    def initialize(*values)
      @values, @calls = values, []
    end
    def rand
      value = @values[[@calls.length, @values.length - 1].min]
      @calls << value
      value
    end
  end

  def arena(count = 2)
    engine = GameRoomDeathmatch::Engine.new(player_count: count, seed: 81)
    engine.players.each_with_index do |player, index|
      player.x, player.y, player.angle = 4.0, 2.0 + index * 18.0, 0.0
      player.health, player.shield_left = 1_000_000, 0.0
    end
    engine
  end

  def duel(level, random: nil, retaliate: false, fixed_distance: false)
    engine = arena
    bot = GameRoomDeathmatch::Bot.new(0, level: level, seed: 17, random: random)
    engine.inventories[0].clips = 100
    shooter, dummy = engine.players
    shots = hits = 0
    trace = []
    3000.times do |tick|
      if retaliate && tick % 100 == 0
        engine.send(:damage, 1, 0, 1)
      end
      shooter.x, shooter.y, dummy.x, dummy.y = 4.0, 2.0, 4.0, 20.0 if fixed_distance
      before_ammo, before_health = shooter.ammo, dummy.health
      input = bot.input(engine, 0.02)
      assert(input[:forward].to_f >= 0 && input[:strafe].to_f.zero?, 'Bot retreats or strafes instead of the Hard movement path')
      engine.step(0.02, inputs: {0 => input})
      shots += 1 if shooter.ammo >= 0 && shooter.ammo < before_ammo
      hits += 1 if dummy.health < before_health
      trace << input
    end
    {shots: shots, hits: hits, ratio: shots.zero? ? 0.0 : hits.fdiv(shots),
      distance: Math.hypot(shooter.x - dummy.x, shooter.y - dummy.y), trace: trace}
  end

  def hard_trace(klass)
    engine = arena
    bot = klass.new(0)
    result = []
    3000.times do |tick|
      engine.players[1].shield_left = tick.between?(500, 800) ? 10.0 : 0.0
      engine.players[0].health = 0 if tick == 900
      if tick == 925
        engine.players[0].health = 100
        engine.players[0].respawn_left = 0
      end
      input = bot.input(engine, [0.02, 0.03, 0.01][tick % 3])
      engine.step(0.02, inputs: {0 => input})
      result << [input, engine.snapshot]
    end
    Digest::SHA256.hexdigest(JSON.generate(result))
  end
end
