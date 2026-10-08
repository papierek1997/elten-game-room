require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'

h = DeathmatchClientTest::Harness.new(native: true, viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(100)
  engine = h.clients['Alice'].engine
  engine.players[0].x, engine.players[0].y = 5, 2
  engine.players[1].x, engine.players[1].y = 2, 2
  h.surfaces['Bob'].controls[:aim] = 90.0
  h.surfaces['Bob'].controls[:fire] = true
  h.clients['Bob'].instance_variable_set(:@next_send, h.now + 0.04)
  h.advance(1, seconds: 0.01)
  h.surfaces['Bob'].controls[:aim] = 0.0
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(10, seconds: 0.01)
  assert(engine.players[1].angle == 90.0, 'Real guest channel lost relative mouse aiming')
  assert(engine.players[1].ammo == 49 && engine.players[0].health == 93,
    'Quick guest shot did not use same-frame mouse aim before the movement send tick')
  h.advance(30, seconds: 0.01)
  assert(engine.players[1].angle == 90.0 && engine.players[1].ammo == 49, 'A repeated aim snapshot turned or fired twice')
  packets = h.native_bus.sessions['Bob'].sent.map { |data, _to| JSON.parse(data) }
  assert(packets.all? { |packet| packet.dig('d', 'i').length == 3 }, 'Mouse firing changed the three-axis movement lane')
  assert(h.clients['Bob'].instance_variable_get(:@event_sequence) == 2, 'Mouse aiming added traffic beyond fire and trigger release')
  h.surfaces['Alice'].controls[:aim] = -45.0
  h.advance(1)
  h.surfaces['Alice'].controls[:aim] = 0.0
  assert(engine.players[0].angle == 315.0, 'Host-local mouse turn was not applied once')
  puts 'PASS real EventChannel guest relative aim and off-cadence shot -> real Engine; movement stays three-axis and never fires'
  session = h.native_bus.sessions['Bob']
  session.drop = true
  h.surfaces['Bob'].controls[:aim] = 15.0
  h.advance(1)
  h.surfaces['Bob'].controls[:aim] = 0.0
  h.advance(3)
  delayed = session.sent.last.first
  assert(engine.players[1].angle == 90.0, 'Dropped input was applied at the host')
  session.drop = false
  h.surfaces['Bob'].controls[:aim] = 20.0
  h.advance(1)
  h.surfaces['Bob'].controls[:aim] = 0.0
  h.advance(5)
  assert(engine.players[1].angle == 125.0, 'Replacing a lost mouse packet lost part of the turn')
  2.times { h.native_bus.sessions['Alice'].deliver('Bob', delayed) }
  h.advance(5)
  assert(engine.players[1].angle == 125.0 && engine.players[1].ammo == 49, 'Delayed duplicate mouse input rewound aim or fired')
  h.surfaces['Bob'].controls[:turn] = 1
  h.advance(5)
  h.surfaces['Bob'].controls[:turn] = 0
  h.advance(5)
  assert(engine.players[1].angle > 125.0, 'Mouse aim prevented subsequent keyboard turning')
  puts 'PASS real EventChannel cumulative mouse turn survives packet loss, duplication and reordering; keyboard turning remains independent'
ensure
  h.close
end

h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob Watcher],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(100)
  engine = h.clients['Alice'].engine
  body = JSON.parse(h.channels['Bob'].sent.last)['d'].merge('life' => 0)
  malformed = [nil, [], [1], [1, '20'], [-1, 20], [1.5, 20], [1, -1], [1, 360], [1, 20, 3]]
  malformed.each { |aim| h.inject('Alice', 'Bob', body.merge('aim' => aim), kind: 'input', sequence: 10_000) }
  %w[Watcher Mallory].each { |name| h.inject('Alice', name, body.merge('aim' => [1, 90]), kind: 'input', sequence: 10_000) }
  h.advance(1, names: ['Alice'])
  assert(engine.players[1].angle == 0, 'Malformed or spectator mouse aiming moved a player')
  h.inject('Alice', 'Bob', body.merge('aim' => [1, 90]), kind: 'input', sequence: 1000)
  h.advance(1, names: ['Alice'])
  assert(engine.players[1].angle == 90, 'Rejected mouse input poisoned sequence tracking')
  fire = {'action' => 'command', 'command' => 'fire', 'g' => body['g'], 'r' => body['r'], 'aim' => [1, 90], 'life' => 0}
  2.times { h.inject('Alice', 'Bob', fire, sequence: 1) }
  h.advance(20, names: ['Alice'])
  assert(engine.players[1].angle == 90 && engine.players[1].ammo == 49, 'Reliable mouse shot re-applied an input-first angle or duplicate shot')
  h.inject('Alice', 'Bob', fire.merge('aim' => [2, 135]), sequence: 2)
  h.advance(1, names: ['Alice'])
  h.inject('Alice', 'Bob', body.merge('aim' => [2, 135]), kind: 'input', sequence: 1001)
  h.advance(20, names: ['Alice'])
  assert(engine.players[1].angle == 135 && engine.players[1].ammo == 48, 'Event-first mouse aiming was applied twice')
  h.channels.each_value { |channel| channel.epoch = 'epoch2' }
  h.advance(5)
  h.surfaces['Bob'].controls[:aim] = 30.0
  h.advance(1)
  h.surfaces['Bob'].controls[:aim] = 0.0
  h.advance(5)
  assert(engine.players[1].angle == 165, 'New epoch retained stale cumulative mouse counters')
  h.inject('Alice', 'Bob', body.merge('aim' => [100, 270]), kind: 'input', sequence: 10_000, epoch: 'epoch1')
  h.advance(1, names: ['Alice'])
  assert(engine.players[1].angle == 165, 'Old-epoch mouse motion entered the new session')
  puts 'PASS mouse numeric/seat validation, both lane arrival orders, deduplication and epoch isolation'
ensure
  h.close
end
