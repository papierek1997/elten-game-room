class SoundEffect; end unless defined?(SoundEffect)
require_relative '../../../lib/deathmatch/echo_geometry'
require_relative '../../../lib/deathmatch/echo_effect'

module FrontNormalTest
  Map = Struct.new(:bounds, :walls)

  def self.assert(value, message)
    raise message unless value
  end

  def self.scene(distance, step, heading)
    walls = {0 => [-100, distance, 100, distance + 1], 90 => [distance, -100, distance + 1, 100],
      180 => [-100, -distance - 1, 100, -distance], 270 => [-distance - 1, -100, -distance, 100]}
    map = Map.new([-100, -100, 100, 100], [walls.fetch(heading)])
    GameRoomDeathmatch::EchoGeometry.reflections(0, 0, heading, step, map: map, doors: nil)
  end

  def self.run
    front = GameRoomDeathmatch::EchoFront
    assert(front::BOOST_DB.keys.sort == front::PROFILES.keys.sort, 'Every recording needs a measured balance')
    assert(front::BOOST_DB.values.all? { |db| db >= 0 && db <= front::MAX_BOOST_DB }, 'Invalid balance boost')
    count = 0
    front::PROFILES.each_key do |asset|
      [0, 1].product([0, 90, 180, 270], [6, 4, 3, 2, 1.5, 1], [0, 3, 6, 9, 12]).each do |step, heading, distance, db|
        config = scene(distance, step, heading)
        original = Marshal.dump(config)
        tap = config[:taps].fetch(0)
        updated = front.apply(config[:taps], asset, 10**(db / 20.0)).fetch(0)
        azimuth = Math.atan2(updated[:position][0], -updated[:position][2]) * 180 / Math::PI
        assert(azimuth.abs <= 1, "#{asset}: lateral drift at #{[step, heading, distance, db]}")
        assert(updated[:delay] == tap[:delay], 'Propagation delay changed')
        assert(updated[:gain] >= tap[:gain] && updated[:gain] <= tap[:gain] * 10**(4 / 20.0) + 1e-9, 'Invalid raw gain')
        assert(Marshal.dump(config) == original, 'Geometry was mutated')
        count += 1
      end
    end
    config = scene(1, 1, 0)
    config[:taps][0][:normal].freeze
    effect = GameRoomDeathmatch::EchoEffect.new.configure(**config, gain: 10**(6 / 20.0), front_profile: 'deathmatch_step_12_2')
    clone = effect.audio_clone
    pending = clone.instance_variable_get(:@pending)
    assert(pending[:taps][0][:normal] == config[:taps][0][:normal], 'Clone lost wall normal')
    assert(pending == effect.instance_variable_get(:@pending), 'Clone lost normal or boost profile')
    clone.close
    effect.close
    [0, 1, 2, 3, 4, 5, 15, 180].each do |angle|
      radians = angle * Math::PI / 180
      weight = front.normal_weight([Math.sin(radians), 0, -Math.cos(radians)])
      expected = [[(5 - angle) / 3.0, 0].max, 1].min
      assert((weight - expected).abs < 1e-12, 'Normal sector transition changed')
    end
    physical = config[:taps]
    [0.36, 0.4, 0.625].product([0, 1], [6, 9, 12]).each do |distance, step, db|
      taps = scene(distance, step, 0)[:taps]
      profile = front::PROFILES.fetch('deathmatch_step_20_1')
      legacy = front.raised(taps[0][:position], front.elevation_floor(profile, 10**(db / 20.0)))
      actual = front.apply(taps, 'deathmatch_step_20_1', 10**(db / 20.0))
      assert(actual[0][:position] == legacy, 'Very near centring worsens existing R4 overloads')
    end
    assert(front.apply(physical, 'unknown', 2).equal?(physical), 'Unknown source changed')
    assert(front.apply(physical, 'deathmatch_step_12_2', 5).equal?(physical), 'Unsupported strength changed')
    puts "PASS #{count} normal directions, all recordings/strengths, four wall orientations, gain floor/cap, immutable geometry, clone and sector transition"
  end
end
FrontNormalTest.run
