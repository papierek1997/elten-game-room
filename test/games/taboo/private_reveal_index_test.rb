require_relative "../../support/ui"
require_relative "../../support/elten_array_shuffle"
require_relative "../../../lib/game_surfaces"
require_relative "../../../games/taboo"
require_relative "../../support/assertions"
include GameRoomTest::Assertions

# Count visits, not elapsed time. The review should never have to scan every
# phrase again for each reveal, even when the owner sends receipts backwards.
class TabooSlotVisits < Hash
  attr_reader :visits

  def each_value
    super do |slot|
      @visits = @visits.to_i + 1
      yield slot
    end
  end

  def values
    @visits = @visits.to_i + size
    super
  end
end

game = GameRoomGames::Taboo.new
players = %w[Alice Bob Carol Dave]
count = 160
[false, true].each do |wrong_repeat|
  state = game.initial_state(players, game.default_options)
  game.send(:initialize_private_taboo, state, {'__private_viewer'=>'Alice'})
  state.merge!(phase: :describing, current_player: 'Alice', turn: 1, taboo_slots: TabooSlotVisits.new)
  apply = lambda do |action, id, proof = nil|
    event = {'action'=>action, 'value'=>id, '__server_pool'=>proof}
    game.send(:apply_private_taboo, state, event, 'Alice', host: true)
  end
  slots = []
  # Use the tail of a real-sized pool, then force a repeated first phrase
  # at the boundary. All other phrases are ordinary draws.
  count.times do |i|
    if i == 0 || i == count - 1
      pool = 'a' * 16 + i.to_s
      assert(apply.call('private_deal', "#{state[:cycle]}|#{pool}"), 'pool')
      assert(apply.call('private_ready', pool), 'ready')
      state[:private_pools][pool][:remaining] = count - 1 if i == 0
    end
    pool = state[:private_pool]
    game.send(:next_card, state)
    id = state[:card]
    slots << id
    assert(apply.call('taboo_draw', id, {'operation'=>'take', 'pool_id'=>pool,
      'draw_id'=>"draw#{i}", 'count'=>1, 'remaining'=>state[:private_pools][pool][:remaining]-1}), 'draw')
  end
  assert(apply.call('taboo_repeat', slots.last), 'repeat')
  state[:phase] = :review
  order = (0...count).to_a
  order.reverse! if wrong_repeat
  order.each do |i|
    slot = state[:taboo_slots].fetch(slots[i])
    value = i == count - 1 ? (wrong_repeat ? 1 : count - 1) : i + 1
    proof = {'operation'=>'reveal', 'draw_id'=>slot[:draw], 'pool_id'=>slot[:pool], 'values'=>[value]}
    assert(!game.send(:private_review_ready?, state), 'A draw still lacks a public proof')
    assert(apply.call('taboo_show', slots[i], proof), 'reveal')
  end
  assert(game.send(:private_review_ready?, state), 'Not ready after every accepted reveal')
  assert_equal(wrong_repeat ? :invalid_repeat : nil, state[:private_error])
  visits = state[:taboo_slots].visits.to_i
  assert(visits <= count * 2, "Rechecked all historical phrases: #{visits} visits for #{count} draws")
end
puts 'PASS private Taboo: repeated phrase verified in either reveal order without a full history scan'
