require_relative 'model_contract'

module GameRoomTest
  # The v1 UNO trace contains three one-card draws. Compare the original
  # replay byte-for-byte apart from the two new draw-receipt fields, checked
  # separately below. Never change the fixture or the replay used for play.
  module UnoDrawContract
    extend Assertions
    module_function

    def checkpoint(env)
      actual = ModelContract.checkpoint(env)
      legacy = env.replay.dup
      draws = []
      legacy.history = legacy.history.map do |entry|
        next entry unless entry.field == 'cards_drawn'
        draws << [entry.key, entry.actor, entry.kind, entry.value]
        entry.dup.tap { |line| line.field = line.value = nil }
      end
      expected = env.events.filter_map do |row|
        ["draw:#{env.repository.event_id(row)}", row.fetch('actor'), :draw, 1] if row['action'] == 'draw'
      end
      assert_equal(expected, draws, 'Wrong draw receipt for the reference UNO deal')
      actual['replay'] = ContractValues.digest(legacy)
      if env.events.size == 15
        # Bob drew a playable yellow seven. Only the obsolete bot-only pass
        # disappeared; the actual move, legal card, ordering and RNG stay fixed.
        actions = env.legal_actions(env.active_actor)
        assert_equal(['Bob', %w[play draw], 'Y7b'], [env.active_actor, actions.map { |a| a['action'] }, actions.first['card']])
        actual['legal'] = ContractValues.digest(actions + [{'kind'=>'command', 'action'=>'pass'}])
      end
      actual
    end
  end
end
