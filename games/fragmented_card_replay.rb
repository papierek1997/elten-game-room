# frozen_string_literal: true
require_relative '../lib/game_action_payload'
require_relative '../lib/game_replay_cache'
require_relative '../lib/game_room_localization'

module GameRoomGames
  # A fragmented move is one transaction. Cache only the ordinary table:
  # private ledgers must still observe every account-specific receipt in order.
  module FragmentedCardReplay
    def replay(session, events, repository)
      private_table = GameRoomPrivateCards.enabled?(session)
      if !private_table && events.is_a?(GameRoomSnapshot::Log) && events.owned? &&
          events.size >= payload_cache_minimum && repository.respond_to?(:replay_authentication_identity)
        input = payload_replay_input(session, events, repository)
        return cached_payload_replay(input, session, repository) if input
      end
      state = initial_payload_state(repository.players_for(session), session, private_table)
      history, accepted, seen = [starting_history(state[:players])], [], {}
      GameRoomActionPayload.each(events, id, repository, session, controls: private_table) do |data, actor, batch|
        next unless (next_state = accepted_payload_state(state, data, actor, batch, session, repository, seen, history))
        state = next_state
        accepted.concat(batch)
      end
      payload_replay_result(state, history, accepted, session)
    end

    private

    def incremental_public_seat_replay?; true; end

    def payload_cache_minimum; 1; end
    def payload_replay_dependencies(_options); []; end

    def initial_payload_state(players, session, private_table)
      state = initial_state(players, options_from_json(session['options']))
      GameRoomPrivateCardLedger.initialize_state(state, session) if private_table
      state
    end

    def payload_replay_input(session, events, repository)
      @payload_replay_cache ||= GameRoomReplayCache.new
      @payload_replay_cache.public_input(session, events, repository)
    rescue GameRoomReplayCache::Input::UnserializableContext
      nil
    end

    def cached_payload_replay(input, session, repository)
      options = options_from_json(session['options'])
      state, _, indices, history = @payload_replay_cache.reduce(input, context: id,
        identities: [repository, GameRoomLocalization.cache_token, *payload_replay_dependencies(options)]) do |old, prefix|
        state, seen, old_indices, old_history = old || [initial_state(input.players, options), {}]
        indices = GameRoomSnapshot::Log.appending(old_indices)
        history = GameRoomSnapshot::HistoryLog.appending(old_history)
        history << starting_history(input.players) unless old
        GameRoomActionPayload.each_appended(input, id, prefix) do |data, actor, batch|
          next unless (next_state = accepted_payload_state(state, data, actor, batch, input.session, repository, seen, history))
          state = next_state
          batch.each { |row| indices << input.index_of(row) }
        end
        [state, seen, indices.finish, history.finish]
      end
      payload_replay_result(state, history, input.accepted_rows(indices), session)
    end

    def accepted_payload_state(state, data, actor, batch, session, repository, seen, history)
      return if state[:phase] == :finished || batch.any? { |row| seen[repository.event_id(row)] }
      event = data ? batch.last.merge('action'=>data['action'], '__payload'=>data) : batch.last
      additions = []
      next_state = apply_payload_transaction(state, event, actor, session, repository, additions)
      return unless next_state
      history.concat(additions)
      batch.each { |row| seen[repository.event_id(row)] = true }
      next_state
    end

    def payload_replay_result(state, history, accepted, session)
      GameRoomSessionClock.attach(state, session)
      Replay.new(board: state[:board], players: state[:players], current_player: state[:current_player],
        winner: state[:winner], draw: state[:draw], state: state, history: history, accepted_events: accepted)
    end
  end
end
