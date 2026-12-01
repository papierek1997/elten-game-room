module GameRoomGames
  module NamedDrawText
    using GameRoomLocalization::Translations
    private

    def named_draw_text(leaders, participants)
      return unless leaders.size.between?(2, participants.size - 1)
      names = leaders.map { |leader| block_given? ? yield(leader) : participant_name(leader) }
      _("The game ended in a draw between %{players}.") % {players: names.join(', ')}
    end
  end

  # Some games call a tie for first a draw, even when other players finish
  # below them. Keep their winner/draw rules; name only the people who tied.
  module NamedLeaderDraw
    include NamedDrawText

    def result_text(replay)
      if replay.draw && replay.finished?
        text = named_draw_text(final_draw_leaders(replay.state), replay.players)
        return text if text
      end
      super
    end

    private

    def record_leader_result(state, leaders, id, history)
      state[:winner] = leaders.one? ? leaders.first : nil
      state[:draw] = !leaders.one?
      entry = result_history(event_id: id, winner: state[:winner], draw: state[:draw])
      label = named_draw_text(leaders, state.fetch(:players))
      entry.text = label if label
      history << entry
    end
  end

  # Both Wars rank each participant by the number of cards they still own.
  # A game supplies the public count, never the identities of private cards.
  module WarCardStandings
    include NamedLeaderDraw

    def tournament_placement_result(replay, options:)
      super.merge(winners: final_draw_leaders(replay.state), draw: false)
    end

    def tournament_placement_scores(replay, options:)
      {scores: replay.players.to_h { |player| [player, total(replay.state, player)] }, order: 'higher'}
    end

    private

    def final_draw_leaders(state)
      players = state.fetch(:players)
      best = players.map { |p| total(state, p) }.max
      players.select { |p| total(state, p) == best }
    end
  end
end
