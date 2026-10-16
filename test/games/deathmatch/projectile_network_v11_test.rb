require_relative '../../support/deathmatch_lms'
require_relative '../../support/deathmatch_levelled_sessions'
$game_room_test_user = 'Alice'

h = DeathmatchLMSTest::Harness.new(options: {'deathmatch_professions' => 1, 'mode' => 'deathmatch', 'frag_limit' => 0})
begin
  %w[Alice Bob].each { |name| h.surfaces[name].on_deathmatch_command.call('profession', 'partisan') }
  h.advance(100)
  host, guest = h.clients.values_at('Alice', 'Bob')
  e = host.engine
  source, target = e.players.values_at(1, 0)
  source.x, source.y, source.angle = 4, 2, 0
  target.x, target.y, target.shield_left = 4, 22, 0
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(3, seconds: 0.02)
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(8, seconds: 0.02)
  assert(target.health == 100, 'Guest bow still hits immediately')
  assert(e.snapshot['a'].first && e.snapshot['a'].first[6].zero?, 'No in-flight owner state')
  assert(guest.snapshot['a'].first && guest.snapshot['a'].first[6].zero?, 'Guest did not receive moving arrow')
  assert(GameRoomDeathmatch::CombatState.decode(guest.snapshot['c'], 2)[0][5].zero?, 'Guest poison before arrival')
  h.advance(35, seconds: 0.02)
  host.instance_variable_set(:@next_send, 0.0)
  h.advance(4, seconds: 0)
  assert(target.health == 70, 'Arrival damage missing')
  assert(host.snapshot['a'] == guest.snapshot['a'], 'Arrow result disagrees between clients')
  assert(host.snapshot['c'] == guest.snapshot['c'], 'Arrival poison disagrees between clients')
  assert(guest.snapshot['p'][0][3] == 70, 'Guest health disagrees')
  rows = guest.snapshot['a']
  body = {'action' => 'arrows', 'g' => host.instance_variable_get(:@generation),
    'r' => host.instance_variable_get(:@roster), 'arrows' => rows}
  packet = JSON.parse(host.send(:encode_packet, body, kind: 'state', sequence: 50_000))
  before = guest.snapshot
  guest.send(:receive_arrows, 'Bob', packet, h.now)
  assert(guest.snapshot.equal?(before), 'Guest forged authoritative arrows')
  [-1, '1', nil].each do |bad|
    invalid = Marshal.load(Marshal.dump(packet))
    invalid['d']['arrows'][0][5] = bad
    guest.send(:receive_arrows, 'Alice', invalid, h.now)
    assert(guest.snapshot.equal?(before), 'Malformed ETA accepted')
  end
  ['old', nil].each do |epoch|
    guest.send(:receive_arrows, 'Alice', packet.merge('e' => epoch), h.now)
    assert(guest.snapshot.equal?(before), 'Old epoch accepted')
  end
  guest.send(:receive_arrows, 'Alice', packet, h.now)
  h.now += 0.31
  guest.send(:merge_arrows, h.now)
  assert(guest.snapshot['a'].empty? && before['a'] == rows, 'Stale projectile presentation mutated old snapshot or survived timeout')
  guest.send(:receive_arrows, 'Alice', packet, h.now)
  assert(guest.snapshot['a'].empty?, 'Duplicate revived expired projectile')
  h.transfer_to('Bob')
  h.advance(40)
  assert(h.clients.values.all? { |client| client.snapshot.fetch('a', []).empty? }, 'Handover retained old projectile')
  h.assert_agreement
  puts 'PASS real EventChannel guest release, in-flight snapshots, arrival damage/poison agreement, authentication, timeout, duplicate and handover reset'
ensure
  h.close
end
