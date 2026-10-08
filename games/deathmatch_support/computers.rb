require_relative '../../lib/deathmatch/bot_levels'

module GameRoomGames
  using GameRoomLocalization::Translations
  module DeathmatchComputers
    def computer_level_choices
      GameRoomDeathmatch::BotLevels.labels.map { |value, label| OptionChoice.new(value: value, label: label) }
    end

    def default_computer_level; 'normal'; end

    def options_with_computer(options, bots:, participant:, level:)
      result = normalize_options(options)
      key = GameRoomDeathmatch::BotLevels::KEY
      levels = GameRoomDeathmatch::BotLevels.normalize(result[key])
      tokens = bots.map { |bot| GameRoomParticipants.bot_name_token(bot) }.compact
      levels.select! { |token, _| tokens.include?(token) }
      token = GameRoomParticipants.bot_name_token(participant)
      levels[token] = level if token && GameRoomDeathmatch::BotLevels::VALUES.include?(level)
      result.merge(key => levels)
    end

    def table_options_after_edit(previous, edited)
      key = GameRoomDeathmatch::BotLevels::KEY
      previous.key?(key) ? edited.merge(key => previous[key].dup) : edited
    end

    def computer_added_announcement(participant, level)
      label = computer_level_choices.find { |choice| choice.value == level }.label
      _('%{computer}, level: %{level}.') % {computer: participant_name(participant), level: label}
    end
  end
end
