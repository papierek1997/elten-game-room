# frozen_string_literal: true

require_relative '../lib/game_replay_cache'
require_relative '../lib/game_room_localization'

module GameRoomGames
  # For public reducers only. Persist accepted row positions, never copies
  # of the live events. The off-line and cached paths apply the same rules.
  module PublicEventReplay
    def replay(session, events, repository)
      if events.is_a?(GameRoomSnapshot::Log) && events.owned? && events.size >= public_replay_cache_minimum &&
          repository.respond_to?(:replay_authentication_identity)
        input = public_replay_input(session, events, repository)
        return cached_public_replay(input, repository) if input
      end

      players = repository.players_for(session)
      state = initial_public_replay_state(players, session)
      accepted = []
      history = [initial_public_history_entry(players, state)]
      reduce_public_events(state, events, repository, session, {}, history) { |row, _| accepted << row }
      public_replay_result(state, accepted, history)
    end

    private

    def incremental_public_seat_replay?; true; end

    def public_replay_cache_minimum; 1; end

    def initial_public_replay_state(players, session)
      initial_state(players, options_from_json(session['options']))
    end

    def initial_public_history_entry(players, _state); starting_history(players); end

    def public_replay_result(state, accepted, history)
      Replay.new(board: nil, players: state[:players], current_player: state[:current_player], winner: state[:winner],
        draw: state[:draw] == true, accepted_events: accepted, history: history, state: state)
    end

    def public_replay_input(session, events, repository)
      @public_replay_cache ||= GameRoomReplayCache.new
      @public_replay_cache.public_input(session, events, repository)
    rescue GameRoomReplayCache::Input::UnserializableContext
      # Some callers attach process-local data not used by the game rules.
      nil
    end

    def cached_public_replay(input, repository)
      state, _, indices, history = @public_replay_cache.reduce(input, context: id,
        identities: public_replay_identities(repository)) do |before, prefix|
        if before
          state, seen, old_indices, old_history = before
        else
          state = initial_public_replay_state(input.players, input.session)
          seen = {}
        end
        indices = GameRoomSnapshot::Log.appending(old_indices)
        history = GameRoomSnapshot::HistoryLog.appending(old_history)
        history << initial_public_history_entry(input.players, state) unless before
        reduce_public_events(state, input.events.drop(prefix), input, input.session, seen, history) do |_, n|
          indices << prefix + n
        end
        [state, seen, indices.finish, history.finish]
      end
      public_replay_result(state, input.accepted_rows(indices), history)
    end

    def public_replay_identities(repository)
      [repository, GameRoomLocalization.cache_token]
    end
  end

  # Cache only the authenticated table log: commitments and publicly revealed
  # answers. Unsent answers and nonces stay in the individual player's vault.
  module TimedSubmissionReplay
    include PublicEventReplay

    def replay(session, events, repository)
      super.tap { |result| GameRoomSessionClock.attach(result.state, session) }
    end

    private

    def awaiting_answer_reveal?(state, actor)
      player_hash_key?(state[:commitments], actor) && !player_hash_key?(state[:reveals], actor)
    end

    # A seat replacement needs the complete historical, per-roster projection.
    def incremental_public_seat_replay?; false; end

    def public_replay_input(session, events, repository)
      return unless repository.replay_authentication_identity && content_registry.respond_to?(:cache_token)
      # The counter wakes the screen when the host confirms a timestamp. It is
      # not an input to these rules. An actual correction is still detected in
      # the authenticated prefix, session start, freeze time or clock offset.
      super(session.reject { |key, _| key == '__clock_revision' }, events, repository)
    end

    def public_replay_identities(repository)
      super + [content_registry.cache_token]
    end

    def initial_public_replay_state(players, session)
      super.tap { |state| HiddenSubmissions::Cleanup.start(state, session) }
    end

    def reduce_public_events(state, events, repository, session, _seen, history)
      frame = GameRoomReduction::Frame.new(state: state, players: state[:players], options: state[:options],
        history: history, winner: state[:winner], draw: state.fetch(:draw, false))
      events.each_with_index do |row, index|
        input = GameRoomReduction.decode(row, session, repository)
        next unless input
        timestamp = GameRoomReduction.timestamp(row)
        input.timestamp = GameRoomSessionClock.from_server(session, timestamp, event: row) if timestamp
        yield row, index if apply_replay_event(frame, input)
      end
      # A cached prefix already has these derived fields. Append them after any
      # rule-specific fields created by this batch, just as on a full replay.
      state.delete(:winner)
      state.delete(:draw)
      state[:winner], state[:draw] = frame.winner, frame.draw
    end

    def public_replay_result(state, accepted, history)
      Replay.new(board: [], players: state[:players], current_player: current_actor(state),
        winner: state[:winner], draw: state[:draw], accepted_events: accepted, history: history, state: state)
    end
  end

  # The same rule reducer runs in both modes. Account-specific hands must
  # never be read from, or written to, the ordinary table's prefix cache.
  module AccountCardReplay
    include PublicEventReplay

    private

    def public_replay_input(session, events, repository)
      super unless GameRoomPrivateCards.enabled?(session)
    end

    def initial_public_replay_state(players, session)
      state = super
      GameRoomPrivateCardLedger.initialize_state(state, session) if GameRoomPrivateCards.enabled?(session)
      state
    end

    def reduce_public_events(state, events, repository, session, _seen, history)
      events.each_with_index do |event, index|
        break if state[:phase] == :finished
        yield event, index if apply_replay_event(state, event, session, repository, history)
      end
    end

  end

  # For rules that accept at most one action per authenticated event ID. A
  # rejected row must not reserve its ID against a later, valid delivery.
  module DistinctAccountCardReplay
    include AccountCardReplay

    private

    def reduce_public_events(state, events, repository, session, seen, history)
      events.each_with_index do |event, index|
        break if state[:phase] == :finished
        id = repository.event_id(event)
        next if seen[id] || !apply_replay_event(state, event, session, repository, history)
        seen[id] = true
        yield event, index
      end
    end
  end

  # Only committed start/point rows enter this cache. Paddle input, physics,
  # peer packets and the game-specific scoring rules stay in their own clients.
  module RealtimePointReplay
    include PublicEventReplay
    using GameRoomLocalization::Translations
    private

    def point_replay_model(players, session, options, valid)
      owner = session['__insertion_user'].to_s
      owner = session['player_one'].to_s if owner.empty?
      owner = players.first.to_s if owner.empty?
      assignment = team_assignment(options, players: players) if valid
      {players: players, authority: owner, valid: valid, winner: nil,
        teams: assignment&.seats, units: assignment ? assignment.team_ids : players,
        labels: valid ? score_labels(options, players) : players.map { |p| participant_name(p) },
        data: {options: options, scores: [0, 0], rally: 0, owner: session['__table_owner'] || owner}}
    end

    def reduce_public_events(model, events, repository, session, _seen, history)
      return unless model[:valid]
      events.each_with_index do |event, index|
        break if model[:winner]
        author = event['__insertion_user'] || repository.actor_of(event, session)
        next unless same_user?(author, event['__authority_user'] || model[:authority])
        yield(event, index) if apply_score_event(model, event, repository, session, history)
      end
    end

    def point_scored_history(model, side, event_id)
      units, labels = model.values_at(:units, :labels)
      scores = model[:data][:scores]
      HistoryEntry.new(key: "point:#{event_id}", event_id: event_id, actor: units[side], kind: :move,
        text: _('%{player} scores. %{first}: %{one}; %{second}: %{two}.') % {
          player: labels[side], first: labels[0], one: scores[0], second: labels[1], two: scores[1] })
    end

    def point_winner_history(model, side, event_id)
      model[:winner] = model[:units][side]
      result = result_history(event_id: event_id, winner: model[:winner])
      result.text = _('%{player} won the game.') % { player: model[:labels][side] } if model[:teams]
      result
    end

    def public_replay_result(model, accepted, history)
      Replay.new(board: nil, players: model[:players], current_player: nil, winner: model[:winner], draw: false,
        accepted_events: accepted, history: history, state: model[:data])
    end
  end
end
