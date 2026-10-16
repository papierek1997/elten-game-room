require_relative '../lib/deathmatch/test_match'

module GameRoomDeveloper
  SETTINGS_KEY = 'deathmatch_developer'.freeze
  DEFAULTS = GameRoomDeathmatch::TestMatch::DEFAULT_PROFILE
  module_function

  def settings(values)
    source = values.is_a?(Hash) && values[SETTINGS_KEY].is_a?(Hash) ? values[SETTINGS_KEY] : {}
    DEFAULTS.to_h do |key, default|
      value = source[key]
      value = if default.is_a?(Integer)
        value.is_a?(Integer) && value.between?(1, 1000) ? value : default
      else
        value == true
      end
      [key, value]
    end
  end

  def table_profile(values)
    settings(values).slice('main_level', 'seasonal_level', 'unlock_professions').freeze
  end
end
