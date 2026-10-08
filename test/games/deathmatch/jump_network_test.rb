require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'

h = DeathmatchClientTest::Harness.new(native: true, viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(100)
  host, guest = h.clients.values_at('Alice', 'Bob')
  engine = host.engine
  guest.instance_variable_set(:@next_send, h.now + 0.04)
  h.surfaces['Bob'].controls.merge!(commands: ['jump'], fire: true)
  h.advance(1, seconds: 0.01)
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(10, seconds: 0.01)
  assert(engine.players[1].jump_left > 0, 'An off-cadence guest jump did not reach the real Engine through EventChannel')
  assert(engine.players[1].ammo == 50, 'Same-frame fire overtook the jump command')
  assert(guest.snapshot['p'][1][10] > 0, 'Guest did not receive its authoritative flight state')
  session = h.native_bus.sessions['Bob']
  packets = session.reliable_sent.map { |data, _to| JSON.parse(data) }
  assert(packets.map { |p| p.dig('d', 'command') } == %w[jump fire fire_release], 'Jump and fire did not share the single ordered command lane')
  assert(packets.first.dig('d', 'aim') == [0, 0.0] && packets.first.dig('d', 'life') == 0, 'A zero-revision jump was not life-bound')
  first_jump = session.reliable_sent.first.first
  h.advance(35)
  2.times { h.native_bus.sessions['Alice'].deliver_event('Bob', first_jump) }
  h.advance(10)
  assert(engine.snapshot['fx'].count { |fx| fx[1] == 'jump' && fx[2] == 1 } == 1, 'A delayed duplicate caused another jump after recovery')
  assert(session.sent.all? { |data, _| JSON.parse(data).dig('d', 'i').length == 3 }, 'Jump changed the replaceable movement lane')
  h.surfaces['Alice'].controls[:commands] = ['jump']
  h.advance(1)
  assert(engine.players[0].jump_left > 0 && host.instance_variable_get(:@event_sequence).zero?, 'Host-local jump failed or queued a network command')
  puts 'PASS real Client/EventChannel/Engine off-cadence jump, zero-revision life binding, jump-before-fire order, duplicate rejection and host-local jump'
ensure
  h.close
end
