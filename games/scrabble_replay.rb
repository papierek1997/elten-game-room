require_relative 'fragmented_card_replay'

module GameRoomGames
  module ScrabbleReplay
    include FragmentedCardReplay
    private

    def payload_cache_minimum; 12; end
    def payload_replay_dependencies(options); [selected_content_pack(options)]; end

    def initial_payload_state(players, session, private_table)
      state = super
      state[:hands] = state[:racks] if private_table
      state
    end

    def apply_payload_transaction(state, event, _actor, session, repository, additions)
      # Ordinary invalid placements never mutate the board or rack. Private
      # disclosures can change several structures and must remain atomic.
      candidate = state[:private_cards] ? copy_state(state) : state
      candidate if apply_replay_event(candidate, event, session, repository, additions)
    end
  end
end
