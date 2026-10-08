require_relative '../../support/deathmatch_client'

h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(5)
  host = h.clients.fetch('Alice')
  body = JSON.parse(h.channels['Bob'].sent.last)['d'].merge('i' => [1, 0, 0])
  sequence = host.instance_variable_get(:@input_sequences).fetch('bob') + 1
  player = host.engine.players[1]
  player.health, player.shield_left = 1, 0.0
  host.engine.send(:damage, 0, 1, 1)
  h.advance(1, names: ['Alice'])
  h.commit_kill
  10.times { host.engine.step(1.0) }
  assert(player.health > 0 && player.deaths == 1, 'Fixture did not respawn')
  before = [player.x, player.y]
  h.inject('Alice', 'Bob', body, kind: 'input', sequence: sequence)
  h.advance(1, names: ['Alice'])
  assert([player.x, player.y] == before, 'Movement from the previous life moved the respawned player')
  assert(host.instance_variable_get(:@input_sequences).fetch('bob') < sequence, 'Stale life consumed the sequence')
  assert(body['life'] == 0, 'Input without turning did not include a life identifier')
  malformed = [body.reject { |key, _| key == 'life' }, body.reject { |key, _| key == 'aim' }]
  [nil, '1', 1.0, -1, GameRoomRealtime::Protocol::MAX_SEQUENCE + 1].each { |life| malformed << body.merge('life' => life) }
  malformed.each do |invalid|
    h.inject('Alice', 'Bob', invalid, kind: 'input', sequence: sequence + 100)
    h.advance(1, names: ['Alice'])
  end
  assert(host.instance_variable_get(:@input_sequences).fetch('bob') < sequence, 'Invalid life poisoned input ordering')
  player.x, player.y, player.angle = 4.0, 4.0, 0.0
  h.inject('Alice', 'Bob', body.merge('life' => 1), kind: 'input', sequence: sequence)
  h.advance(1, names: ['Alice'])
  assert(player.y > 4.0 && !host.paused, 'Valid input after respawn did not move')
  # Also protect the cached input between receipt and a life transition.
  player.deaths += 1
  before = [player.x, player.y]
  h.advance(1, names: ['Alice'])
  assert([player.x, player.y] == before, 'Cached movement survived its life')
  puts 'PASS stale/missing/malformed life, cached input expiry and fresh post-respawn movement'
ensure
  h.close
end
