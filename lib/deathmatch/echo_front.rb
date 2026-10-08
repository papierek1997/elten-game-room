require_relative 'echo_front_data'
require_relative 'echo_front_balance_data'

module GameRoomDeathmatch
  module EchoFront
    MIN_ELEVATION = -20.0 * Math::PI / 180.0
    END_CELLS = 9.0
    STRENGTHS = [0, 3, 6, 9, 12].freeze
    PROFILE_STEP_DB = 0.25
    NORMAL_END = 5 * Math::PI / 180.0
    NORMAL_FULL = 2 * Math::PI / 180.0
    MAX_BOOST_DB = 4.0

    def self.apply(taps, asset, strength = 1.0)
      profile = PROFILES[asset]
      return taps unless taps.size == 1 && profile
      tap = taps[0]
      return taps unless tap[:frontal] && tap[:material] == :wall && tap[:distance]
      return taps if tap[:distance] >= END_CELLS
      return taps if strength > 10**(STRENGTHS.last / 20.0) + 1e-10
      elevation = elevation_floor(profile, strength)
      position = raised(tap[:position], elevation)
      gain = tap[:gain]
      weight = normal_weight(tap[:normal])
      if weight > 0
        alignment = weight * [[(tap[:distance] - 0.8) / 0.2, 0].max, 1].min
        if alignment > 0
          horizontal = Math.hypot(position[0], position[2])
          physical_azimuth = Math.atan2(position[0], -position[2])
          normal_azimuth = Math.atan2(tap[:normal][0], -tap[:normal][2])
          azimuth = physical_azimuth + alignment * (normal_azimuth - physical_azimuth)
          position = [Math.sin(azimuth) * horizontal, position[1], -Math.cos(azimuth) * horizontal].freeze
        end
        if BOOST_DB.fetch(asset, 0.0) > 0
          db = strength > 1 ? 20 * Math.log10(strength) : 0.0
          headroom = [[(12 - db) / 6.0, 0].max, 1].min
          approach = [[(END_CELLS - tap[:distance]) / (END_CELLS - 3.4), 0].max, 1].min
          gain *= 10**(BOOST_DB[asset] * headroom * approach * weight / 20.0)
        end
      end
      position.equal?(tap[:position]) && gain == tap[:gain] ? taps : [tap.merge(position: position, gain: gain)]
    end

    def self.normal_weight(normal)
      return 0.0 unless normal
      angle = Math.atan2(normal[0], -normal[2]).abs
      [[(NORMAL_END - angle) / (NORMAL_END - NORMAL_FULL), 0].max, 1].min
    end

    def self.elevation_floor(profile, strength)
      return -Math::PI / 2 if strength > 10**(STRENGTHS.last / 20.0) + 1e-10
      db = strength > 1 ? 20 * Math.log10(strength) : 0.0
      index = [profile.size - 2, (db / PROFILE_STEP_DB).floor].min
      fraction = (db - index * PROFILE_STEP_DB) / PROFILE_STEP_DB
      degrees = profile[index] + (profile[index + 1] - profile[index]) * fraction
      (degrees + 1e-10).floor * Math::PI / 180.0
    end

    def self.raised(position, minimum = MIN_ELEVATION)
      x, y, z = position
      horizontal = Math.hypot(x, z)
      elevation = Math.atan2(y, horizontal)
      return position if elevation >= minimum || horizontal.zero?
      scale = Math.cos(minimum) / horizontal
      [x * scale, Math.sin(minimum), z * scale].freeze
    end
  end
end
