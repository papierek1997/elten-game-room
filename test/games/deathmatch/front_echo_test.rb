class SoundEffect; end unless defined?(SoundEffect)
require_relative '../../../lib/deathmatch/echo_geometry'
require_relative '../../../lib/deathmatch/echo_effect'
require_relative '../../../lib/deathmatch/maps'
require_relative '../../../lib/deathmatch/doors'

module FrontEchoTest
  Map = Struct.new(:bounds, :walls)
  Geometry = GameRoomDeathmatch::EchoGeometry
  Effect = GameRoomDeathmatch::EchoEffect

  class Engine
    attr_reader :interpolation, :positions

    def initialize
      @interpolation = []
      @positions = {}
    end

    def add_effect(*) = @interpolation.size
    def set_bilinear(handle, value) = @interpolation[handle] = value
    def remove_effect(*) = nil
    def process(handle, audio, *position)
      @positions[handle] = position
      audio.unpack('e*').flat_map { |value| [value, value] }.pack('e*')
    end
  end

  def self.assert(value, message)
    raise message unless value
  end

  def self.scene(kind, distance, step = 0, heading = 0)
    front = [-100, distance, 100, distance + 1]
    left = [-distance - 1, -100, -distance, 100]
    right = [distance, -100, distance + 1, 100]
    walls = {front: [front], left: [left], right: [right], corridor: [left, right], end: [front, left, right], open: []}.fetch(kind)
    Geometry.reflections(0, 0, heading, step, map: Map.new([-100, -100, 100, 100], walls), doors: nil)
  end

  def self.render(configuration, pcm, effect_class = Effect)
    effect = effect_class.new.configure(**configuration, gain: 1.0, source_samples: pcm.bytesize / 4,
      front_profile: 'deathmatch_step_12_1').reset
    (0...pcm.bytesize).step(3840).map do |offset|
      effect.process(pcm.byteslice(offset, 3840), 48_000, 1)
    end.join
  ensure
    effect&.close
  end
end

class PhysicalEchoReference < FrontEchoTest::Effect
  def configure(**options)
    super(**options.merge(front_profile: nil))
  end
end

class Audio3DEffect
  class << self
    attr_accessor :test_engine
    def engine(*) = test_engine
  end
end

pcm = ([0.1] + [0.0] * 1919).pack('e*')
[0, 1].each do |step|
  [0.35, 0.5, 1, 1.5, 2, 3, 4, 6].each do |distance|
    configuration = FrontEchoTest.scene(:front, distance, step)
    FrontEchoTest.assert(configuration[:taps].size == 1, 'Isolated front wall lost its reflection')
    engine = Audio3DEffect.test_engine = FrontEchoTest::Engine.new
    FrontEchoTest.render(configuration, pcm)
    FrontEchoTest.assert(engine.interpolation == [false, false], 'Frontal processing must not reintroduce bilinear HRTF')
    expected_y = [configuration[:taps][0][:position][1], Math.sin(-20 * Math::PI / 180)].max
    FrontEchoTest.assert((engine.positions[1][1] - expected_y).abs < 1e-9,
      "Front wall at #{distance} cells must respect the -20 degree floor")
    FrontEchoTest.assert(distance < 1 || Math.atan2(engine.positions[1][0], -engine.positions[1][2]).abs <= Math::PI / 180,
      "Front wall at #{distance} cells must remain centred for foot #{step}")
    [:left, :right, :corridor, :end, :open].each do |kind|
      engine = Audio3DEffect.test_engine = FrontEchoTest::Engine.new
      config = FrontEchoTest.scene(kind, distance, step)
      actual = FrontEchoTest.render(config, pcm)
      FrontEchoTest.assert(actual == FrontEchoTest.render(config, pcm, PhysicalEchoReference), "#{kind}: baseline PCM changed")
    end
  end
end
{front: 0, right: 90, left: 270}.each do |kind, facing|
  [0, 90, 180, 270].each do |heading|
    config = FrontEchoTest.scene(kind, 2, 0, heading)
    FrontEchoTest.assert(config[:taps].all? { |tap| tap[:frontal] == (heading == facing) }, 'Wall normal classification did not follow the heading')
  end
end
front = GameRoomDeathmatch::EchoFront
FrontEchoTest.assert(front::PROFILES.keys.sort == GameRoomDeathmatch::EchoCompensation::AMOUNTS.keys.sort,
  'Every source recording must have a frontal calibration')
config = FrontEchoTest.scene(:front, 2)
FrontEchoTest.assert(front.apply(config[:taps], 'unknown').equal?(config[:taps]), 'Unknown profile must retain the physical path')
front::PROFILES.each do |asset, profile|
  FrontEchoTest.assert(profile.size == 49 && profile.all? { |angle| (-90..-20).cover?(angle) }, "Unbounded direction #{asset}")
  profile.each_with_index do |angle, index|
    db = index * front::PROFILE_STEP_DB
    gain = 10**(db / 20.0)
    actual = front.elevation_floor(profile, gain) * 180 / Math::PI
    FrontEchoTest.assert((actual - angle).abs < 1e-9, "Wrong strength knot #{asset}/#{db}")
    transformed = front.apply(config[:taps], asset, gain).fetch(0)
    [:delay, :material, :distance, :normal].each do |key|
      FrontEchoTest.assert(transformed[key] == config[:taps][0][key], "Presentation changed #{key}")
    end
    extra_db = front::BOOST_DB.fetch(asset) * [[(12 - db) / 6.0, 0].max, 1].min
    expected_gain = config[:taps][0][:gain] * 10**(extra_db / 20.0)
    FrontEchoTest.assert((transformed[:gain] - expected_gain).abs < 1e-9, 'Wrong measured frontal balance')
  end
  FrontEchoTest.assert(front.apply(config[:taps], asset, 10).equal?(config[:taps]), 'Uncalibrated high strength must be physical')
end
FrontEchoTest.assert((front.elevation_floor([-20, -30] + [-90] * 47, 10**(0.125 / 20)) * 180 / Math::PI + 25).abs < 1e-9,
  'Intermediate strength must interpolate the direction, not the gain')
fx = FrontEchoTest::Effect.new.configure(**config, gain: 10**(6 / 20.0),
  front_profile: 'deathmatch_step_12_2', source_samples: 1920).reset
copy = fx.audio_clone
FrontEchoTest.assert(fx.instance_variable_get(:@pending) == copy.instance_variable_get(:@pending), 'Clone changed or reapplied the profile')
first = fx.process(pcm.byteslice(0, 3840), 48000, 1)
FrontEchoTest.assert(fx.instance_variable_get(:@groups).flatten[0][:position] != config[:taps][0][:position],
  'Clone/reset fixture must exercise an active raised presentation')
FrontEchoTest.assert(copy.process(pcm.byteslice(0, 3840), 48000, 1) == first, 'Clone retained streaming state')
fx.reset
FrontEchoTest.assert(fx.process(pcm.byteslice(0, 3840), 48000, 1) == first, 'Reset retained streaming state')
fx.close
copy.close
puts 'PASS isolated frontal elevation/strength interpolation without gain loss; clone/reset; unchanged side/corridor/dead-end/open paths'

if ENV['ELTEN_ROOT'] || ARGV.include?('--native')
  Object.send(:remove_const, :Audio3DEffect)
  require_relative '../../support/deathmatch_audio_native'

  def difference_from_dry(configuration, pcm)
    dry = FrontEchoTest.render(configuration.merge(taps: []), pcm).unpack('e*')
    wet = FrontEchoTest.render(configuration, pcm).unpack('e*')
    tap = configuration[:taps].fetch(0)
    shift = (tap[:delay] * 48_000).round * 2
    restored = dry.each_index.map { |index| (wet[index + shift].to_f - dry[index + shift].to_f) / tap[:gain] }
    restored.zip(dry).map { |echo, direct| (echo - direct).abs }.max
  end

  begin
    [0, 1].each do |step|
      [0.35, 0.5, 1, 2, 3, 4].each do |distance|
        configuration = FrontEchoTest.scene(:front, distance, step)
        difference = difference_from_dry(configuration, pcm)
        FrontEchoTest.assert(difference > 1e-5, "Front reflection collapsed to the foot HRIR: #{distance} cells, foot #{step}, difference #{difference}")
        [:left, :right, :corridor, :end, :open].each do |kind|
          config = FrontEchoTest.scene(kind, distance, step)
          FrontEchoTest.assert(FrontEchoTest.render(config, pcm) == FrontEchoTest.render(config, pcm, PhysicalEchoReference), "#{kind}: native PCM differs from the physical reference")
        end
      end
    end
    {'rtr_arena' => [150, 27.5, 0], 'rtr_clocktower' => [16, 177.5, 180]}.each do |id, listener|
      map = GameRoomDeathmatch::Maps.fetch(id)
      config = FrontEchoTest::Geometry.reflections(*listener, 0, map: map, doors: GameRoomDeathmatch::Doors.new(map))
      FrontEchoTest.assert(config[:taps].size == 1 && config[:taps][0][:frontal], "#{id}: fixture is not a lone front wall")
      FrontEchoTest.assert(difference_from_dry(config, pcm) > 1e-5, "#{id}: reflection collapsed to the foot HRIR")
    end
    engine = Audio3DEffect.engine(48_000, 20)
    FrontEchoTest.assert(engine.instance_variable_get(:@effects).compact.empty?, 'Native echo handles leaked')
    puts 'PASS native frontal HRIR differs from the foot at 0.35/0.5/1/2/3/4 cells and on Arena/Clocktower; side/corridor/open PCM byte-identical'
  ensure
    Audio3DEffect.free
    Bass.free
  end
else
  puts 'NOT RUN native front echo: pass --native with ELTEN_ROOT and ELTEN_HOST_SOURCE'
end
