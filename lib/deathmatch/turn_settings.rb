module GameRoomDeathmatch
  module TurnSettings
    DEFAULTS = {'turn_step' => 5, 'turn_start_speed' => 90.0,
      'turn_max_speed' => 540.0, 'turn_ramp' => 0.25, 'turn_hold_delay_ms' => 80.0}.freeze
    STEPS = [1, 2, 3, 5].freeze
    SPEED_RANGE = (1.0..720.0).freeze
    RAMP_RANGE = (0.0..3.0).freeze
    HOLD_DELAY_RANGE = (0.0..500.0).freeze

    module_function

    def normalize(source)
      values = DEFAULTS.to_h do |key, default|
        value = source[key]
        valid = if key == 'turn_step'
          value.is_a?(Integer) && STEPS.include?(value)
        else
          (value.is_a?(Integer) || value.is_a?(Float)) && value.finite? &&
            range(key).cover?(value)
        end
        value = default unless valid
        [key, key == 'turn_step' ? value : value.to_f]
      end
      values['turn_max_speed'] = [values['turn_start_speed'], values['turn_max_speed']].max
      values
    end

    def range(key)
      case key
      when 'turn_ramp' then RAMP_RANGE
      when 'turn_hold_delay_ms' then HOLD_DELAY_RANGE
      else SPEED_RANGE
      end
    end
  end
end
