require_relative '../game_participants'

module GameRoomDeathmatch
  module BotLevels
    using GameRoomLocalization::Translations
    KEY = 'deathmatch_bot_levels'.freeze
    VALUES = %w[novice normal easy medium hard training].freeze
    PROFILES = {
      'medium' => {reaction: 0.5, error: 5.0, burst: 0.6, initiative: 1.0},
      'easy' => {reaction: 1.2, error: 12.0, burst: 0.6, initiative: 0.1},
      'normal' => {reaction: 1.2, error: 13.6, burst: 0.6, initiative: 0.1, follow: 0.9},
      'novice' => {reaction: 1.2, error: 22.5, burst: 0.6, initiative: 0.1, follow: 0.7, fire_rate: 0.5, health: 200}
    }.transform_values(&:freeze).freeze
    module_function

    def labels
      {'novice' => _('Easy'), 'normal' => _('Normal'), 'easy' => _('Hard'),
        'medium' => _('Insane'), 'hard' => _('Impossible'),
        'training' => _('Training (dodges without attacking)')}
    end

    def normalize(value)
      return {} unless value.is_a?(Hash)
      value.each_with_object({}) do |(token, level), result|
        next unless GameRoomBotNames.name_for(token) && VALUES.include?(level)
        result[token] = level
        break result if result.length == 8
      end
    end

    def for_participant(options, participant)
      token = GameRoomParticipants.bot_name_token(participant)
      normalize(options[KEY]).fetch(token, 'hard')
    end
  end
end
