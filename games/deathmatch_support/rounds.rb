module GameRoomGames
  using GameRoomLocalization::Translations
  module DeathmatchRounds
    def lms?(state)
      state[:options]['mode'] == 'lms'
    end

    def initial_round_state(count)
      {round: 1, lives: Array.new(count, 3), round_scores: Array.new(count, 0),
        round_players: Array.new(count, true), round_phase: :playing, round_winner: nil}
    end

    def round_transition_allowed?(state, action, value)
      return false unless lms?(state)
      next_round = action == 'dm_round_start'
      number = state[:round] + (next_round ? 1 : 0)
      return false unless value == "#{number}:#{state[:kill_sequence]}"
      next_round ? state[:round_phase] == :intermission :
        state[:round_phase] == :playing && state[:lives].count(&:positive?) <= 1
    end

    def apply_round_transition(state, players, action, event_id, history)
      if action == 'dm_round_start'
        state[:round] += 1
        state[:lives] = players.each_index.map { |seat| active_seat?(state, seat) ? 3 : 0 }
        state[:round_players] = players.each_index.map { |seat| active_seat?(state, seat) }
        state[:round_phase], state[:round_winner] = :playing, nil
        text = _('Round %{round} started. Everyone has 3 lives.') % {round: state[:round]}
      else
        state[:round_phase] = :intermission
        seat = state[:lives].index { |lives| lives > 0 }
        state[:round_winner] = seat
        if seat
          state[:round_scores][seat] += 1
          text = _('%{player} won round %{round}. Rounds won: %{score}.') % {
            player: participant_name(players[seat]), round: state[:round], score: state[:round_scores][seat]}
          winner = players[seat] if state[:round_scores][seat] >= state[:options]['round_limit']
        else
          text = _('Round %{round} ended in a draw.') % {round: state[:round]}
        end
      end
      history << HistoryEntry.new(key: "round:#{event_id}", event_id: event_id, kind: :move, text: text)
      history << result_history(event_id: event_id, winner: winner) if winner
      winner
    end

    def valid_kill?(state, value, player_count)
      match = kill_match(value, state[:kill_sequence], player_count)
      return false unless match
      killer, victim = match.captures.map(&:to_i)
      return false unless active_seat?(state, killer) && active_seat?(state, victim)
      return false if state[:teams] && state[:teams][killer] == state[:teams][victim]
      return true unless lms?(state)
      state[:round_phase] == :playing && state[:round_players][killer] && state[:lives][victim] > 0
    end

    def lms_kill_history(state, players, killer, victim, event_id)
      state[:lives][victim] -= 1
      text = _('%{killer} defeated %{victim}. Lives left: %{lives}.') % {
        killer: participant_name(players[killer]), victim: participant_name(players[victim]), lives: state[:lives][victim]}
      HistoryEntry.new(key: "kill:#{event_id}", event_id: event_id, actor: players[killer], kind: :move, text: text)
    end

    def describe_event(event, repository, replay, viewer)
      messages = super
      return messages unless lms?(replay.state) && replay.accepted_events.include?(event)
      joined = replay.history.find { |entry| entry.event_id == repository.event_id(event) }
      if event['action'] == 'dm_join' && joined && same_user?(joined.actor, viewer)
        messages << _('You will enter at the start of the next round.')
      elsif event['action'] == 'dm_kill'
        victim = event['value'].split(':').last.to_i
        if same_user?(replay.players[victim], viewer)
          prefix = replay.accepted_events.take_while { |accepted| accepted != event } + [event]
          round = prefix.reverse.take_while { |accepted| accepted['action'] != 'dm_round_start' }
          lost = round.count { |accepted| accepted['action'] == 'dm_kill' && accepted['value'].split(':').last.to_i == victim }
          messages << (lost == 3 ? _('You are out until the round ends.') :
            _('You lost a life. Lives left: %{lives}.') % {lives: 3 - lost})
        end
      end
      messages
    end
  end
end
