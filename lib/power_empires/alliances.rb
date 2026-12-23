# frozen_string_literal: true
require_relative '../game_teams'

module GameRoomPowerEmpires
  class Alliances < GameRoomTeams::Assignment
    using GameRoomLocalization::Translations
    def validation_error
      _('Choose at least two different alliances.') if @seats.uniq.size<2
    end

    # Empty labels in the editor are not competitors in a match.
    def seats_for(players)
      used=@seats.uniq.sort
      super.map { |team| used.index(team) }
    end

    def team_ids
      @seats.uniq.sort.map { |team| "team:#{team}" }
    end

    private

    def automatic_seats
      Array.new(@players.length) { |i| i%2 }
    end
  end
end
