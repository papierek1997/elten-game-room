require_relative '../game_room_localization'

module GameRoomPong
  # Players are the display names occupying these seats when the point fell.
  module ScoreText
    using GameRoomLocalization::Translations
    module_function

    def labels(players, teams)
      return players unless players.size == 4 && teams
      [0, 1].map do |team|
        first, second = players.each_index.filter_map { |seat| players[seat] if teams[seat] == team }
        _('Team %{team}: %{players}') % {team: %w[A B][team],
          players: _('%{first} and %{second}') % {first: first, second: second}}
      end
    end

    def point(labels, scores, viewer)
      order = viewer == 1 ? [1, 0] : [0, 1]
      order.map { |i| "#{labels[i]}: #{scores[i]}" }.join('; ') + '.'
    end
  end
end
