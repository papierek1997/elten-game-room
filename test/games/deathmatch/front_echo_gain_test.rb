class SoundEffect; end unless defined?(SoundEffect)
require_relative '../../../lib/deathmatch/echo_geometry'
require_relative '../../../lib/deathmatch/echo_effect'

module FrontEchoGainTest
  Map = Struct.new(:bounds, :walls)

  def self.tap(distance, step, heading)
    map = Map.new([-100, -100, 100, 100], [[-100, distance, 100, distance + 1]])
    GameRoomDeathmatch::EchoGeometry.reflections(0, 0, heading, step, map: map, doors: nil)[:taps].first
  end

  def self.gain(effect, tap)
    tap ? effect.send(:tap_gain, tap) : 0.0
  end

  def self.run
    failures = []
    count = 0
    GameRoomDeathmatch::EchoFront::PROFILES.each_key do |asset|
      [0, 1].product([-44, -30, -4.75, -2.5, 0, 2.5, 4.75, 30, 44], [0, 3, 6, 9, 12]).each do |step, heading, db|
        effect = GameRoomDeathmatch::EchoEffect.new.configure(foot: [0, -1, 0], taps: [], gain: 10**(db / 20.0)).reset
        previous = Float::INFINITY
        (20..240).each do |index|
          distance = index / 20.0
          physical = tap(distance, step, heading)
          adjusted = physical && GameRoomDeathmatch::EchoFront.apply([physical], asset, 10**(db / 20.0)).first
          actual, baseline = gain(effect, adjusted), gain(effect, physical)
          failures << [asset, step, heading, db, distance, :attenuated, actual, baseline] if actual + 1e-9 < baseline
          failures << [asset, step, heading, db, distance, :excess_boost, actual, baseline] if actual > baseline * 10**(4 / 20.0) + 1e-9
          failures << [asset, step, heading, db, distance, :nonmonotonic, actual, previous] if actual > previous + 1e-9
          previous = actual
          count += 1
        end
        effect.close
      end
    end
    unless failures.empty?
      warn failures.first(12).map(&:inspect).join("\n")
      raise "#{failures.size} frontal gain regressions across #{count} real geometry/strength cases"
    end
    puts "PASS #{count} real frontal tap gains: no attenuation, boost <=4 dB and monotonic over 1..12 cells, both feet, nine headings, 0/3/6/9/12 dB"
  end
end

FrontEchoGainTest.run
