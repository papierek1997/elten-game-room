require_relative '../../support/pong_relay'

players = %w[Alice Bob Carol Dave]
[[players, 0.008], [players - ['Alice'], 0.008], [players, :drop]].each do |enabled, fast_path|
  rig = PongRelayFixture.new(players: players, express_players: enabled, rpc_delay: 0.04)
  begin
    rig.express_delay = fast_path
    rig.one_way = ->(_from, _to, packet) { packet.dig('d', 'action') == 'hit' ? 0.24 : 0.016 }
    rig.ready
    h, host = rig.h, rig.h.clients.fetch('Alice')
    h.press(players.fetch(host.engine.server))
    rig.advance(30)
    actor = players.fetch(host.engine.rotation.hitter(host.engine.turn))
    hitter = h.clients.fetch(actor)
    side = players.index(actor)
    hitter.engine.ball.merge!('x' => hitter.engine.paddles[side],
      'y' => hitter.engine.rotation.team(side).zero? ? 3.0 : 17.0)
    h.press(actor)
    rig.advance(10)
    h.clients.each do |name, client|
      early = name == actor || (enabled.include?(actor) && enabled.include?(name) && fast_path != :drop)
      assert_equal(early ? 2 : 1, client.engine.turn, "wrong delivery for #{name}, #{enabled}, #{fast_path}")
    end
    rig.advance(36)
    h.clients.each_value do |client|
      assert_equal(2, client.engine.turn)
      assert_equal(1, client.engine.events.count { |_, kind, *_| kind == 'hit' }, 'duplicate impact sound')
    end
    assert(rig.transmissions.any? { |t| t[:sender] == actor && t[:packet].dig('d', 'action') == 'hit' &&
      t[:targets].sort == (players - [actor]).sort }, 'mandatory peer delivery was lost')
  ensure
    rig.close
  end
end
puts 'PASS doubles: immediate real hit, reliable fallback, mixed clients, exactly one contact per seat'
