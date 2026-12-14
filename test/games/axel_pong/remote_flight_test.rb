require_relative '../../support/pong_client'

# Reproduce the two independent clocks of a rally, not a local game with a bot.
failures = []
check = ->(condition, message) { failures << message unless condition }
[0, 1].each do |side|
  a, b = [side, 1 - side].map do |seat|
    GameRoomPong::PeerEngine.new(side: seat, authority: seat.zero?, first_server: 1 - side,
      guest: 1, level: 6, rng: Random.new(812))
  end
  assert(b.strike(1 - side) && a.apply_return(b.take_transition), 'initial serve')
  # Choose a pre-contact speed that gives 0.45290 just above 1.4 * 0.323.
  increment = 0.323 * (0.02 + Random.new(812).rand * 0.03)
  a.ball.merge!('x' => 17.12345, 'y' => side.zero? ? 5.2 : 14.8, 'speed' => 0.45290 - increment)
  assert(a.strike(side), 'early return')
  msg = a.take_transition
  raw = GameRoomRealtime::Protocol.encode(match: 'test', epoch: 'game', sequence: 2, kind: 'event', body: msg)
  packet = GameRoomRealtime::Protocol.decode(raw, match: 'test', epoch: 'game')
  assert(b.apply_return(packet['d']), 'rejected hit')
  check.call(a.ball['y'] == b.ball['y'] && b.distance_to(1 - side) == 20,
    'early strike gives players different flight lengths')
  check.call(a.ball['speed'] == b.ball['speed'] && a.ball['lateral'] == b.ball['lateral'],
    'loss of precision at lateral acceleration threshold')
  39.times { [a, b].each { |e| e.step([{}, {}]) } }
  check.call((a.ball['x'] - b.ball['x']).abs < 1e-8, 'trajectory diverged after crossing the speed threshold')
  # A diagonal remains diagonal up to the edge of the opponent's court.
  # Being inside the contact zone is not a confirmed hit or miss.
  a.ball.merge!('y' => side.zero? ? 19.125 : 0.875, 'dx' => 1, 'lateral' => 0.2, 'x' => 18.0, 'speed' => 0.25)
  x = a.ball['x']
  4.times do |step|
    a.step([{}, {}])
    x += 0.2 * (0.985 ** step) * (step == 3 ? 0.5 : 1.0)
    check.call((a.ball['x'] - x).abs < 1e-8, 'diagonal motion stopped or changed speed before the line')
  end
  seq = a.events.last.first
  a.ball['x'] = 28.95
  a.ball['lateral'] = 0.2
  a.ball['y'] = side.zero? ? 19.75 : 0.25
  a.step([{}, {}])
  remaining = a.distance_to(1 - side)
  check.call(a.ball['x'] == 29.0 && a.ball['dx'] == 1 && remaining.zero? && a.events.last.first == seq,
    'phantom wall in the last contact frame')
  13.times { a.step([{}, {}]) }
  check.call(a.distance_to(1 - side).zero?, 'unanswered prediction did not stop at the line')
  before = a.ball.dup
  seq = a.events.last.first
  10.times { a.step([{}, {}]) }
  check.call(a.ball == before && a.events.last.first == seq && !a.goal,
    'late remote contact caused lateral drift or a phantom wall')
end

h = PongHarness.new
begin
  h.advance(220)
  h.clients.values_at('Alice', 'Bob').each do |client|
    e = client.engine
    e.ball.merge!('x' => 28.95, 'y' => 10.0, 'speed' => 0.2, 'dy' => 1, 'dx' => 1, 'lateral' => 0.2)
    e.step([{}, {}])
    check.call(e.events.count { |fx| fx[1] == 'wall' } == 1, 'player waited for a network sound to hear the wall')
  end
  h.advance(3)
  check.call(h.network['alice'].event_sent.none? { |packet| JSON.parse(packet)['d']['action'] == 'wall' },
    'cosmetic wall used a reliable sequence number ahead of a return')
ensure
  h.close
end
# After a point a delayed durable snapshot can leave the guest with a later
# countdown than the host. A real accepted host serve must end that local
# countdown, without letting stale input start the rally.
h = PongHarness.new
begin
  h.clients.each_value { |c| c.define_singleton_method(:first_server) { 0 } }
  h.advance(220)
  h.accept_point('0:0')
  host, guest = h.clients.values_at('Alice', 'Bob')
  h.advance(50)
  wait = guest.send(:rally_state)
  wait.ready_at = host.send(:rally_state).ready_at + 0.45
  h.advance(1) while host.paused && h.now < 15
  assert(host.engine.server == 0 && !host.paused && guest.paused, 'unequal readiness fixture')
  h.press('Alice')
  h.advance(3)
  check.call(guest.engine.turn == 1 && !guest.paused && guest.engine.ball['y'] > 0,
    'accepted serve stood still until the receiving clock expired')
ensure
  h.close
end
raise failures.uniq.join('; ') unless failures.empty?
puts 'PASS Pong: identical full-length flights and acceleration, no phantom lateral steps or blocking wall events'
