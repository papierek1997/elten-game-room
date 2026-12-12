# encoding: UTF-8
require_relative 'difficulty'

module GameRoomDarts
  module Preferences
    LOCATOR_ASSETS = {
      'round' => 'darts_locator_round',
      'clear' => 'darts_locator_clear',
      'bright' => 'darts_locator_bright'
    }.freeze
    DEFAULTS = {'locator_sound'=>'round', 'public_rankings'=>false,
      'unlocked_difficulty'=>Difficulty::BASE_HIGHEST, 'unlocked_account'=>'',
      'sharing_account'=>'', 'private_records_in_history'=>false, 'mouse_input'=>true}.freeze

    module_function

    def normalize(values)
      values = values.is_a?(Hash) ? values : {}
      choice = values['locator_sound'].to_s
      {'locator_sound'=>LOCATOR_ASSETS.key?(choice) ? choice : DEFAULTS['locator_sound'],
        'public_rankings'=>values['public_rankings'] == true,
        'unlocked_difficulty'=>Difficulty.normalize_highest(values['unlocked_difficulty']),
        'unlocked_account'=>owner(values['unlocked_account']),
        'sharing_account'=>owner(values['sharing_account']),
        'private_records_in_history'=>values['private_records_in_history'] == true,
        'mouse_input'=>values.key?('mouse_input') ? values['mouse_input'] == true : DEFAULTS['mouse_input']}
    end

    def owner(value)
      return '' unless value.is_a?(String) && value.valid_encoding? && value.bytesize <= 64
      value.strip.downcase
    end

    def read(program)
      return DEFAULTS unless program.respond_to?(:darts_preferences, true)

      for_account(program.send(:darts_preferences), current_account)
    end

    def for_account(values, account)
      values = normalize(values)
      account = owner(account)
      if account.empty? || values['sharing_account'] != account
        values.merge!('public_rankings'=>false, 'private_records_in_history'=>false, 'sharing_account'=>'')
      end
      if account.empty? || values['unlocked_account'] != account
        values.merge!('unlocked_difficulty'=>Difficulty::BASE_HIGHEST, 'unlocked_account'=>account)
      end
      values
    end

    def current_account
      Session.name.to_s.strip.downcase if defined?(Session) && Session.respond_to?(:name)
    end

    def locator_asset(values)
      LOCATOR_ASSETS.fetch(normalize(values)['locator_sound'])
    end
  end
end
