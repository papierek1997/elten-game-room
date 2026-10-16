require_relative '../../support/deathmatch_lms'
require_relative '../../support/deathmatch_levelled_sessions'
$game_room_test_user = 'Alice'
h = DeathmatchSessionTest::Harness.new(users: %w[Alice Bob Carol Dave Erin Fred Grace Heidi],
  options: {'deathmatch_professions' => 1, 'frag_limit' => 0, 'map' => 'rtr_the_actual_rode_to_rage'})
begin
  h.advance(60)
  ids = GameRoomDeathmatch::Professions::IDS.cycle.take(8)
  h.clients.each_key.with_index do |name, seat|
    h.surfaces[name].on_deathmatch_command.call('profession', ids[seat])
  end
  h.advance(80)
  assert(h.replay.state[:professions] == ids, 'Eight choices not committed')
  host, guest = h.clients.values_at('Alice', 'Bob')
  e = host.engine
  e.players.each_with_index do |player, seat|
    player.x, player.y, player.angle = 100.125 + seat, 100.375 + seat, 123.875
  end
  e.send(:apply_poison, 2, 0)
  e.send(:kill_bonus, 1)
  e.command(1, 'weapon_select_4')
  e.command(1, 'ability_left')
  e.command(2, 'ability_right')
  state = e.snapshot
  body = {'action' => 'snapshot', 'state' => state, 'g' => host.instance_variable_get(:@generation),
    'r' => host.instance_variable_get(:@roster), 'paused' => false}
  packet = host.send(:encode_packet, body, kind: 'state', sequence: 1000)
  parsed = JSON.parse(packet)
  assert(packet.bytesize <= GameRoomRealtime::Protocol::MAX_BYTES, 'Eight profession rows exceeded packet cap')
  assert(!parsed['d']['state'].key?('c') && parsed['d']['state']['p'].length == 8, 'Combat state occupied the primary effect budget')
  assert(guest.send(:valid_snapshot?, parsed['d']['state']), 'Guest rejected authoritative combat state')
  host.instance_variable_set(:@snapshot, state)
  host.send(:send_combat)
  combat = h.native_bus.sessions['Alice'].sent.map { |data, _| JSON.parse(data) }.reverse.find { |row| row.dig('d', 'action') == 'combat' }
  assert(combat.dig('d', 'combat') == state['c'], 'Auxiliary packet lost combat state')
  [nil, '', state['c'].upcase, state['c'] + '0', 'z' * state['c'].length].each do |invalid|
    next if invalid == state['c']
    assert(!guest.send(:valid_snapshot?, parsed['d']['state'].merge('c' => invalid)), 'Malformed combat state accepted')
  end
  wrong = GameRoomDeathmatch::CombatState.decode(state['c'], 8)
  wrong[0][0] = 4
  assert(!guest.send(:valid_snapshot?, parsed['d']['state'].merge('c' => GameRoomDeathmatch::CombatState.encode(wrong))), 'Snapshot changed accepted profession')
  puts "PASS eight-seat canonical separate combat state, strict bounds/identity and main packet budget: #{packet.bytesize}/#{GameRoomRealtime::Protocol::MAX_BYTES} bytes"
  rows = 8.times.map { |seat| [2_147_483_640 + seat, seat, 100.12, 100.38, 2, 1.167, 0] }
  arrow_body = {'action' => 'arrows', 'g' => 2_147_483_647, 'r' => host.instance_variable_get(:@roster), 'arrows' => rows}
  data = host.send(:encode_packet, arrow_body, kind: 'state', sequence: 2_147_483_647)
  assert(data.bytesize <= GameRoomRealtime::Protocol::MAX_BYTES && JSON.parse(data)['d']['arrows'] == rows, 'Eight arrows lost data or exceeded packet cap')
  puts "PASS eight-arrow worst-sequence packet budget: #{data.bytesize}/#{GameRoomRealtime::Protocol::MAX_BYTES} bytes"
ensure
  h.close
end

h = DeathmatchSessionTest::Harness.new(options: {'deathmatch_professions' => 1})
begin
  h.advance(60)
  guest, host = h.clients.values_at('Bob', 'Alice')
  body = {'action' => 'profession', 'g' => guest.instance_variable_get(:@generation),
    'r' => guest.instance_variable_get(:@roster), 'entry' => 0, 'profession' => 'partisan'}
  [body.merge('seat' => 0), body.merge('profession' => 'wizard'), body.merge('entry' => 99),
    body.merge('g' => -1), body.merge('r' => 'old')].each do |bad|
    guest.send(:emit_event, bad)
    h.advance(10)
    assert(h.replay.state[:professions] == [nil, nil], 'Invalid guest choice was accepted')
  end
  h.native_bus.sessions['Bob'].fail_next = true
  assert(h.surfaces['Bob'].on_deathmatch_command.call('profession', 'partisan'), 'Choice intent not queued')
  h.advance(160)
  assert(h.replay.state[:professions] == [nil, 'partisan'], 'Reliable retry lost guest choice')
  assert(h.room.events('Alice').count { |event| event['action'] == 'dm_profession' } == 1, 'Choice retry duplicated accepted event')
  assert(h.room.replay('Alice').to_h == h.room.replay('Bob').to_h, 'Choice retry diverged between clients')
  puts 'PASS authenticated own-seat choice, stale roster/generation/entry and malformed rejection, failed-send retry and durable deduplication'
ensure
  h.close
end

h = DeathmatchLMSTest::Harness.new(options: {'deathmatch_professions' => 1, 'mode' => 'deathmatch'})
begin
  h.surfaces['Alice'].on_deathmatch_command.call('profession', 'berserker')
  h.surfaces['Bob'].on_deathmatch_command.call('profession', 'partisan')
  h.transfer_to('Bob')
  h.advance(120)
  assert(h.replay.state[:professions] == %w[berserker partisan], 'Uncommitted local choices were lost across owner handover')
  h.assert_agreement
  assert(h.room.events('Bob').count { |event| event['action'] == 'dm_profession' } == 2, 'Owner handover duplicated choice events')
  puts 'PASS pending local choice follows both directions of owner handover without another Enter'
ensure
  h.close
end
