require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'

h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(5)
  host, guest = h.clients.values_at('Alice', 'Bob')
  assert(guest.snapshot && guest.snapshot['p'].all? { |row| row.length == 15 }, 'Guest rejected the jump timers and loadout in a real host snapshot')
  host.engine.command(0, 'jump')
  h.advance(3)
  assert(guest.snapshot['p'][0][10] > 0 && guest.snapshot['p'][0][11] > 0, 'Guest lost authoritative airborne state')
  body = h.channels['Alice'].sent.reverse.map { |data| JSON.parse(data) }.find { |packet| packet.dig('d', 'action') == 'snapshot' }['d']
  accepted = guest.snapshot
  [10, 11].each do |index|
    [nil, '0.2', true, -0.001, 60.001, Float::INFINITY, Float::NAN, Complex(1, 2)].each do |value|
      malformed = Marshal.load(Marshal.dump(body))
      malformed['state']['p'][0][index] = value
      h.inject('Bob', 'Alice', malformed, kind: 'state', sequence: 100_000)
      guest.frame
      assert(guest.snapshot.equal?(accepted), 'Malformed jump timer replaced a valid snapshot')
    end
  end
  [9, 11, 13, 14, 16].each do |length|
    malformed = Marshal.load(Marshal.dump(body))
    malformed['state']['p'][0] = (malformed['state']['p'][0] + [0]).first(length)
    h.inject('Bob', 'Alice', malformed, kind: 'state', sequence: 100_000)
    guest.frame
    assert(guest.snapshot.equal?(accepted), 'A partial or oversized jump row replaced a valid snapshot')
  end
  [12, 10].each_with_index do |length, index|
    legacy = Marshal.load(Marshal.dump(body))
    legacy['state']['p'].map! { |row| row.first(length) }
    h.inject('Bob', 'Alice', legacy, kind: 'state', sequence: 50_000 + index)
    guest.frame
    assert(guest.snapshot['p'].all? { |row| row.length == length }, 'Legacy rows were rejected or invalid timers poisoned sequencing')
  end
  puts 'PASS real snapshot transport accepts fifteen, twelve and legacy ten fields, rejects partial rows and nonfinite/out-of-bounds jump timers'
ensure
  h.close
end

h = DeathmatchClientTest::Harness.new(native: true, players: %w[Alice Bob Carol Dave Eve Frank Grace Heidi], viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(100)
  engine = h.clients['Alice'].engine
  engine.players.each_with_index do |p, seat|
    p.x, p.y, p.angle, p.kills, p.deaths = 31.65, 23.65, 359.999, 1_000_000, 1_000_000
    engine.command(seat, 'jump')
  end
  h.advance(3)
  state = h.clients['Bob'].snapshot
  assert(state['p'].length == 8 && state['p'].all? { |row| row.length == 15 && row[10] > 0 && row[11] > 0 }, 'Eight airborne seats exceeded the packet budget or lost appended timers')
  assert(h.native_bus.sessions['Alice'].sent.all? { |data, _| data.bytesize <= GameRoomRealtime::Protocol::MAX_BYTES }, 'Jump snapshots exceeded the transport byte limit')
  puts 'PASS eight jumping seats with large scores fit actual EventChannel state packets and preserve all appended timers'
ensure
  h.close
end
