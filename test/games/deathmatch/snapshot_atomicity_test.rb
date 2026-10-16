require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'

h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(5)
  host, guest = h.clients.values_at('Alice', 'Bob')
  map = GameRoomDeathmatch::Maps::Map.new({id: 'snapshot_doors', name: 'Doors',
    width: 3, height: 3, tile_runs: [['1', 4], ['-1', 1], ['1', 4]],
    doors: [], ambient: [], entities: [], warnings: []})
  doors = GameRoomDeathmatch::Doors.new(map)
  guest.instance_variable_set(:@doors, doors)
  sequence = guest.instance_variable_get(:@input_sequences).fetch('alice', -1) + 1
  body = {'action' => 'snapshot', 'g' => guest.instance_variable_get(:@generation),
    'r' => guest.instance_variable_get(:@roster), 'paused' => false}
  packet = {'v' => 1, 'm' => h.channels['Bob'].match, 'e' => h.channels['Bob'].epoch,
    'n' => sequence, 'a' => 0, 'k' => 'state'}
  snapshot = Marshal.load(Marshal.dump(host.snapshot)).merge('d' => '1', 'fx' => [])
  failures = []
  check = ->(condition, message) { failures << message unless condition }

  check.call(guest.send(:valid_snapshot?, snapshot), 'valid snapshot rejected')
  check.call(doors.state == '0', 'validation mutated doors')
  doors.apply_state('0')
  malformed = Marshal.load(Marshal.dump(snapshot))
  malformed['p'][0][3] = -1
  previous = guest.snapshot
  guest.send(:receive_snapshot, 'Alice', packet.merge('d' => body.merge('state' => malformed)), h.now)
  check.call(guest.snapshot.equal?(previous), 'invalid packet replaced the snapshot')
  check.call(doors.state == '0', 'invalid packet opened doors')

  doors.apply_state('0')
  guest.send(:receive_snapshot, 'Alice', packet.merge('d' => body.merge('state' => snapshot)), h.now)
  check.call(doors.state == '1' && guest.snapshot['d'] == '1', 'accepted packet did not apply doors')
  stale = snapshot.merge('d' => '0')
  guest.send(:receive_snapshot, 'Alice', packet.merge('d' => body.merge('state' => stale)), h.now)
  check.call(doors.state == '1' && guest.snapshot['d'] == '1', 'duplicate packet changed doors')
  guest.send(:receive_snapshot, 'Alice', packet.merge('n' => sequence - 1,
    'd' => body.merge('state' => stale)), h.now)
  check.call(doors.state == '1', 'out-of-order packet changed doors')
  raise failures.join('; ') unless failures.empty?
  puts 'PASS snapshot validation is read-only; invalid, duplicate and reordered packets cannot change doors'
ensure
  h.close
end
