require_relative '../game_room_localization'
require_relative 'progression_access'

module GameRoomDeathmatch
  # Match mode belongs to the table, not to the current host or the optional
  # profile editor. Admission uses XP table access, never ELTEN's dev flag.
  module TestMatch
    using GameRoomLocalization::Translations
    KEY = 'deathmatch_developer_test'.freeze
    DEFAULT_PROFILE = {'main_level' => 1, 'seasonal_level' => 1, 'unlock_professions' => false}.freeze
    module_function

    def developer_tools?
      !defined?(GameRoomDeveloper::ProgramSettings).nil?
    end

    def availability_error(access)
      if [:denied, :not_configured].include?(access)
        _('Deathmatch requires access to its experience tables. Playing without this access requires a package with developer tools.') unless developer_tools?
      elsif access != :available
        _('Could not check access to Deathmatch experience tables. Please try again. The match mode has not changed.')
      end
    end

    def creation_options(options, access:, profile: DEFAULT_PROFILE)
      raise ArgumentError, 'Access must be checked before creation' unless [:available, :denied, :not_configured].include?(access)
      error = availability_error(access)
      raise ArgumentError, error if error
      result = options.reject { |key, _| key == KEY }
      if access != :available
        raise ArgumentError, 'Invalid developer profile' unless valid?(profile)
        result[KEY] = profile.dup.freeze
      end
      result
    end

    def access_error(options, access:)
      if options.key?(KEY)
        return _('Invalid developer test profile.') unless valid?(options[KEY])
        return if developer_tools?
      end
      availability_error(access) ||
        (_('This Deathmatch table requires access to experience tables. You can join a test table or create one instead.') if
          !options.key?(KEY) && access != :available)
    end

    def valid?(value)
      value.is_a?(Hash) && value.keys.sort == %w[main_level seasonal_level unlock_professions] &&
        %w[main_level seasonal_level].all? { |key| value[key].is_a?(Integer) && value[key].between?(1, 1000) } &&
        [true, false].include?(value['unlock_professions'])
    end

    class StartGuard
      def initialize(program, account:)
        @program, @account = program, account
      end

      def consume(options)
        access = options.key?(KEY) && TestMatch.developer_tools? ? nil : ProgressionAccess.check(@program, account: @account)
        TestMatch.access_error(options, access: access) || true
      end
    end
  end
end
