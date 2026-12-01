require_relative 'shared_wins'

module GameRoomGames
  module ScoreSheetResults
    include SharedWins

    def score_sheet_winners(replay)
      return [] unless replay.finished?
      score_sheet_leaders(tournament_active_players(replay, options: {}), participant_scores(replay))
    end

    def bot_reward(replay, actor)
      winners = score_sheet_winners(replay)
      return 0.0 if winners.empty? || winners.length == replay.players.length
      winners.any? { |player| same_user?(player, actor) } ? 1.0 : -1.0
    end

    private

    alias shared_outcome_winners score_sheet_winners

    def score_sheet_leaders(players, scores)
      maximum = players.map { |player| scores.fetch(player) }.max
      players.select { |player| scores.fetch(player) == maximum }
    end

  end
end
