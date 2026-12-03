require_relative '../../support/dealt_card_games'
include GameRoomTest::Assertions

t = GameRoomTest::DealtCardTable.new('hearts', count: 4, seed: 33)
g, initial = t.game, t.replay
players = initial.players
packets = players.to_h { |p| [p, g.legal_actions(initial, p).first(3)] }
assert_equal(players.sort, g.active_actors(initial).sort)
orders = [players.reverse, players.rotate, players.rotate(2)]
orders.each_with_index do |order, index|
  order.each do |actor|
    view, card = t.replay, packets.fetch(actor).fetch(index)
    assert(g.concurrent_session_input?(initial, view, card), 'A peer write invalidated a still-current hand choice')
    assert_equal(:ok, t.act(actor, card))
    if t.state[:phase] == :passing
      assert_equal(initial.state[:hands], t.state[:hands], 'The exchange was delivered early')
      assert_equal(:invalid, t.act(actor, card))
      assert_equal(index < 2, g.active_actors(t.replay).include?(actor))
    end
  end
end
assert_equal(:playing, t.state[:phase])
assert_equal(52, t.state[:hands].values.flatten.uniq.size)
assert(!g.concurrent_session_input?(initial, t.replay, packets.values.first.first), 'A passing action crossed into play')
players.each do |p|
  sender, cards = t.state.fetch(:last_exchange).fetch(:received).fetch(p)
  assert_equal(packets.fetch(sender).map { |a| a.fetch('card') }.sort, cards.sort)
  assert_equal((initial.state[:hands][p] - packets[p].map { |a| a['card'] } + cards).sort, t.state[:hands][p].sort)
end
assert_equal(t.state, g.build_session_game.replay(t.session, t.events, t.repository).state)
puts 'PASS four Hearts seats pass interleaved from the same view; exchange is atomic, private and replayable'
