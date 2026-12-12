module GameRoomGames
  using GameRoomLocalization::Translations
  class Categories
    # Keep original seats and historical actors immutable. Only the roster
    # eligible for subsequent questions/judging shrinks.
    def membership_action(replay, members:, table_owner:)
      state = replay.state
      return nil if replay.finished? || state[:phase] == :interrupted || !members
      absent = remaining_players(state).reject { |player| includes_player?(members, player) }
      judge_missing = state[:options]['judge_mode'] == JUDGE_MASTER &&
        !includes_player?(members, state[:permanent_judge])
      return nil if absent.empty? && !judge_missing
      surface_action('membership', 'remove', 'players' => absent,
        'judge' => table_owner.to_s, 'judge_left' => judge_missing, 'attempt' => state[:attempt])
    end

    def interruption_reason(replay)
      'not_enough_players' if replay.state[:phase] == :interrupted
    end

    def interruption_message
      _("The game was interrupted because fewer than two participants remain.")
    end

    def eliminated_from_game?(replay, viewer)
      includes_player?(replay.state[:departed_players], viewer)
    end

    def current_room_players(replay, players)
      state = replay.state
      playing = players.reject { |player| eliminated_from_game?(replay, player) }
      judge = state[:permanent_judge] if state[:options]['judge_mode'] == JUDGE_MASTER
      playing << judge if judge && !includes_player?(playing, judge)
      playing
    end

    def fixed_participant?(replay, participant)
      return false unless replay && participant.is_a?(String)
      eliminated_from_game?(replay, participant) || includes_player?(replay.state[:judge_successors], participant)
    end

    def tournament_active_players(replay, options:)
      remaining_players(replay.state)
    end

    def master_transfer_error(replay, recipient:)
      error = super
      return error if error || !replay || replay.finished?

      # A successor outside the original seats submits as the controller.
      # Keeping them as judge without that authority would stall the review.
      state = replay.state
      judge = state[:permanent_judge] if state.dig(:options, 'judge_mode') == JUDGE_MASTER
      if judge && !includes_player?(state[:players], judge) && !same_user?(judge, recipient)
        _("Wait until the current game has finished before changing its controller.")
      end
    end

    def tournament_forfeit_continuation(replay, losing_unit:, options:)
      return {'status'=>'unsupported'} unless tournament_competitive_roster?(player_count:replay.players.length, options:options) &&
        %i[setup answering revealing review round_complete].include?(replay.state[:phase])
      active = remaining_players(replay.state)
      return {'status'=>'unsupported'} unless includes_player?(active, losing_unit)

      {'status'=>active.length > 2 ? 'continue' : 'cannot_continue'}
    end

    def moderator_action?(selection)
      selection['kind'] == 'review' ||
        (selection['kind'] == 'command' && %w[start_review cancel_round].include?(selection['action'])) || super
    end

    private

    # The first seat is only the wire actor for host commands. A new host
    # can be a spectator and must never need a contestant seat to moderate.
    def initial_public_replay_state(players, session)
      owner = session['__table_owner']
      super.tap { |state| state[:room_owner] = owner if owner && !same_user?(owner, players.first) }
    end

    def room_owner?(state, viewer)
      same_user?(state[:room_owner] || state[:players].first, viewer)
    end

    def remaining_players(state)
      state[:players].reject { |player| includes_player?(state[:departed_players], player) }
    end

    def remaining_contestants(state)
      remaining_players(state).reject do |player|
        state[:options]['judge_mode'] == JUDGE_MASTER && same_user?(player, state[:permanent_judge])
      end
    end

    def reviewing_actor?(state, actor, authority = nil)
      same_user?(state[:judge], actor) ||
        (owner?(state[:players], actor) && !authority.to_s.empty? && same_user?(state[:judge], authority))
    end

    def membership_plan(selection, state, actor, context)
      return [:not_your_turn, nil] unless owner?(state[:players], actor) && context &&
        selection['action'] == 'remove' && selection['attempt'] == state[:attempt] &&
        same_user?(selection['judge'], context.table_owner)
      names = selection['players']
      return [:invalid, nil] unless names.is_a?(Array) && names.uniq == names &&
        names.all? { |player| includes_player?(remaining_players(state), player) }
      seats = names.map { |player| state[:players].index(player) }
      # The action value has a 64-character wire limit. The authenticated
      # controller already supplies the judge's identity; encode only seats
      # and the attempt, never repeat account names in this value.
      data = [state[:attempt], seats, selection['judge_left'] == true]
      [:ok, event_plan('participants_departed', JSON.generate(data))]
    end

    def reduce_participants_departed(frame, input)
      state = frame.state
      return false if [:finished, :interrupted].include?(state[:phase]) || !owner?(frame.players, input.actor)
      # The existing native controller ledger authenticates this authority at
      # the event's stack position, not at the time of a later replay.
      source = input.source
      authority = source['__authority_user'].to_s
      return false unless source['__controller'] == true && !authority.empty? &&
        same_user?(source['__insertion_user'], authority)
      data = JSON.parse(input.value)
      return false unless data.is_a?(Array) && data.length == 3 &&
        data[0] == state[:attempt] && [true, false].include?(data[2])
      seats = data[1]
      return false unless seats.is_a?(Array) && seats.uniq == seats && seats.all? do |seat|
        seat.is_a?(Integer) && seat.between?(0, frame.players.length - 1) &&
          !includes_player?(state[:departed_players], frame.players[seat])
      end
      departed = seats.map { |seat| frame.players.fetch(seat) }
      permanent = state[:options]['judge_mode'] == JUDGE_MASTER
      judge_departed = includes_player?(departed, state[:judge]) ||
        (permanent && data[2])
      return false if departed.empty? && !judge_departed
      apply_departed_players(frame, input, departed:departed, judge_departed:judge_departed, authority:authority)
    rescue JSON::ParserError
      false
    end

    def reduce_tournament_elimination(frame, input)
      state = frame.state
      departed = tournament_elimination_players(input.source, players:frame.players)
      return false unless departed && !departed.empty? &&
        departed.all? { |player| tournament_forfeit_continuation(Replay.new(players:frame.players, state:state),
          losing_unit:player, options:frame.options)['status'] == 'continue' } &&
        (remaining_players(state) - departed).length >= 2

      (state[:tournament_eliminations] ||= []) << departed
      apply_departed_players(frame, input, departed:departed,
        judge_departed:includes_player?(departed, state[:judge]), authority:nil)
    end

    def apply_departed_players(frame, input, departed:, judge_departed:, authority:)
      state = frame.state
      permanent = state[:options]['judge_mode'] == JUDGE_MASTER
      old_groups = review_index(state) if state[:phase] == :review
      unfinished = [:answering, :revealing, :review].include?(state[:phase])
      rollback_incomplete_scores(state) if unfinished
      state[:departed_players].concat(departed)
      state[:roster_revision] += 1
      state[:judge_queue] -= departed
      if permanent && judge_departed
        # A successor is authenticated by account, not by seat. Replaying a
        # seat under that account would change which answers were eligible.
        state[:permanent_judge] = authority
        (state[:judge_successors] ||= []) << authority unless includes_player?(state[:judge_successors], authority)
      end
      if state[:tie_break_players]
        eligible = remaining_contestants(state)
        state[:tie_break_players].select! { |player| includes_player?(eligible, player) }
      end
      departed.each do |player|
        frame.history << history_entry(input.id,
          _("%{player} left this game.") % {player: participant_name(player)}, player, :departure)
      end
      if unfinished
        HiddenSubmissions::Cleanup.confirm(state, round_id(state), state[:commitments].select do |player, _|
          includes_player?(departed, player)
        end)
        state[:active_players] -= departed
        %i[commitments reveals reveal_parts].each do |key|
          state[key].delete_if { |player, _| includes_player?(departed, player) }
        end
        refresh_review_after_departure(state, old_groups, input.source["sequence"]) if old_groups
      end
      if state[:final_end_round] && state[:options]['judge_mode'] == JUDGE_ROTATING
        remaining = state[:tie_break_players].to_a.empty? ? state[:judge_queue].length :
          [state[:final_end_round] - state[:completed_rounds], state[:judge_queue].length].min
        state[:final_end_round] = state[:completed_rounds] + remaining
      end
      available = remaining_players(state)
      available |= [state[:permanent_judge]] if permanent
      if available.length < minimum_players
        HiddenSubmissions::Cleanup.confirm(state, round_id(state), state[:commitments])
        state[:phase] = :interrupted
        state[:deadline] = 0
        frame.history << history_entry(input.id, scores_text(state, sorted: true), '', :final_scores)
      elsif unfinished && judge_departed
        HiddenSubmissions::Cleanup.confirm(state, round_id(state), state[:commitments])
        state[:phase] = :round_complete
        state[:deadline] = 0
        state[:resume_at] = input.timestamp.to_i + NEXT_ROUND_PAUSE
        state[:active_players] = []
        %i[commitments reveals reveal_parts decisions].each { |key| state[key] = {} }
        state.delete(:review_index)
        state[:review_finished] = false
        frame.history << history_entry(input.id,
          _("The judge left. This round was cancelled."), '', :round_cancelled)
      end
      if state[:phase] == :round_complete && state[:final_end_round] && state[:final_end_round] <= state[:completed_rounds]
        settle_match_if_due(frame, input)
      end
      true
    end

    def refresh_review_after_departure(state, old_groups, sequence)
      groups = state[:review_index] = build_review_index(state)
      # The compact finish packet assigns decisions by position. Keep grades
      # for unchanged answers, but never apply the earlier positional list.
      state[:review_sequence] = sequence if sequence && groups.values != old_groups.values
      state[:decisions] = state[:decisions].select do |id, decision|
        before, item = old_groups[id], groups[id]
        before && item && before[:players] == item[:players] && review_decision_allowed?(item, decision)
      end
      state[:review_finished] = false unless state[:decisions].length == groups.length
    end

    def rollback_incomplete_scores(state)
      state[:round_scores].each { |player, points| state[:scores][player] -= points }
      state[:round_scores] = {}
    end
  end
end
