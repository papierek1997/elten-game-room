module GameRoomGames
  # In an individual game a draw between every seat has no loser. A tie for
  # first place among only some seats is a win for those players. The game,
  # not the presenter, supplies the winners under its own scoring rules.
  module SharedWins
    using GameRoomLocalization::Translations

    def result_text(replay)
      winners = partial_winners(replay)
      winners ? shared_win_text(winners) : super
    end

    def bot_reward(replay, actor)
      winners = partial_winners(replay)
      return super unless winners
      GameRoomParticipants.includes?(winners, actor) ? 1.0 : -1.0
    end

    def result_sound_cue(before_replay:, after_replay:, viewer:, default_cue:)
      return default_cue unless before_replay && !before_replay.finished?
      winners = partial_winners(after_replay)
      return default_cue unless winners
      return nil unless GameRoomParticipants.includes?(after_replay.players, viewer)
      return nil if eliminated_from_game?(before_replay, viewer)
      GameRoomParticipants.includes?(winners, viewer) ? 'win_party' : 'lose_party'
    end

    private

    def partial_winners(replay)
      return unless replay&.draw && replay.finished?
      winners = shared_outcome_winners(replay)
      winners if winners.size.between?(2, replay.players.size - 1)
    end

    def shared_win_text(winners)
      _("Winners: %{players}") % {players: winners.map { |player| participant_name(player) }.join(', ')}
    end

    def finished_result_history(event_id, winners, players)
      return result_history(event_id: event_id, winner: winners.first) if winners.one?
      return result_history(event_id: event_id, draw: true) unless winners.size.between?(2, players.size - 1)
      HistoryEntry.new(key: "result:#{event_id}", text: shared_win_text(winners),
        event_id: event_id, actor: "", kind: :result)
    end
  end
end
