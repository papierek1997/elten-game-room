require_relative 'game_room_localization'

# Pure readouts: a recording contains table options, not a running game.
module GameRoomScoreTargets
  using GameRoomLocalization::Translations
  module_function

  PONG_PRESETS = [7, 11, 21].freeze
  PONG_CUSTOM_RANGE = (2..999).freeze
  BALL_SETS = [1, 2, 3].freeze
  BALL_POINTS = 7

  def points(count)
    return unless count && count.positive?
    n_('Score limit: %{count} point.', 'Score limit: %{count} points.', count) % {count: count}
  end

  def pong_limit(options)
    target = options['target']
    return options['custom_target'] if target == 'custom'
    target if target.is_a?(Integer) && PONG_PRESETS.include?(target)
  end

  def pong_text(options)
    count = pong_limit(options)
    points(count) if count.is_a?(Integer) && PONG_CUSTOM_RANGE.cover?(count)
  end

  def ball_text(options)
    sets = options['sets_to_win']
    return unless sets.is_a?(Integer) && BALL_SETS.include?(sets)
    limit = points(BALL_POINTS)
    return limit if sets == 1
    (n_('First to %{count} set.', 'First to %{count} sets.', sets) % {count: sets}) + ' ' + limit
  end
end
