require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'

h = DeathmatchClientTest::Harness.new(viewers: [], options: {'deathmatch_professions' => 1},
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
h.replay.state[:professions] = %w[berserker partisan]
h.replay.state[:profession_entries] = [0, 0]
%w[Alice Bob Watcher].each { |name| h.add(name) }
begin
  h.advance(5)
  host, guest = h.clients.values_at('Alice', 'Bob')
  packets = h.channels['Alice'].sent.map { |data| JSON.parse(data) }
  combat_packets = packets.select { |packet| packet.dig('d', 'action') == 'combat' }
  states = packets.select { |packet| packet.dig('d', 'action') == 'snapshot' }
  assert(!combat_packets.empty? && combat_packets.length == states.length, 'Combat state lacks the normal snapshot cadence')
  assert(packets.map { |packet| packet['n'] }.uniq.length == packets.length, 'Auxiliary combat reused a global sequence')
  assert(states.all? { |packet| !packet['d']['state'].key?('c') }, 'Combat still displaces primary effects')
  assert(h.channels['Alice'].event_sent.empty?, 'Combat state used reliable RPC traffic')
  assert(guest.snapshot['c'] == host.snapshot['c'] && h.clients['Watcher'].snapshot['c'] == host.snapshot['c'], 'Guest/observer failed to merge combat state')
  assert(h.audios['Bob'].updates.last[0]['c'] == host.snapshot['c'], 'Guest audio missed combat state')
  h.channels['Alice'].drop = true
  combat, state = combat_packets.last['d'], states.last['d']
  before = guest.snapshot
  invalid = [combat.merge('g' => -1), combat.merge('g' => '1'), combat.merge('r' => 'old'),
    combat.merge('extra' => 1), combat.merge('combat' => nil), combat.merge('combat' => []),
    combat.merge('combat' => 'é' * combat['combat'].length), combat.merge('combat' => 'z' * combat['combat'].length),
    combat.merge('combat' => combat['combat'] + '0'), combat.merge('combat' => combat['combat'][0...-1])]
  wrong = GameRoomDeathmatch::CombatState.decode(combat['combat'], 2)
  wrong[1][0] = 4
  invalid << combat.merge('combat' => GameRoomDeathmatch::CombatState.encode(wrong))
  invalid.each do |body|
    h.inject('Bob', 'Alice', body, kind: 'state', sequence: 50_000)
    guest.frame
    assert(guest.snapshot.equal?(before), 'Malformed combat changed the snapshot')
  end
  [['Mallory', nil, nil], ['Bob', nil, nil], ['Alice', 'old', nil], ['Alice', nil, 'other']].each do |sender, epoch, match|
    h.inject('Bob', sender, combat, kind: 'state', sequence: 50_000, epoch: epoch, match: match)
    guest.frame
    assert(guest.snapshot.equal?(before), 'Unauthenticated combat changed the snapshot')
  end
  next_state = Marshal.load(Marshal.dump(state))
  next_state['state']['p'][0][0] += 1
  h.inject('Bob', 'Alice', combat, kind: 'state', sequence: 102)
  h.inject('Bob', 'Alice', next_state, kind: 'state', sequence: 101)
  guest.frame
  assert(guest.snapshot['p'][0][0] == next_state['state']['p'][0][0], 'Combat overtaking players poisoned their high-water mark')
  assert(guest.snapshot['c'] == combat['combat'], 'Reordered combat was lost')
  retained = guest.snapshot
  h.now += 1.9
  h.inject('Bob', 'Alice', next_state, kind: 'state', sequence: 103)
  guest.frame
  assert(guest.snapshot['c'] == combat['combat'], 'Combat expired too early')
  h.now += 0.11
  guest.frame
  assert(!guest.paused && !guest.snapshot.key?('c') && h.channels['Bob'].reasons.empty?, 'Combat expiry froze players or kept stale timers')
  assert(retained['c'] == combat['combat'], 'Combat expiry mutated a presented snapshot')
  h.inject('Bob', 'Alice', combat, kind: 'state', sequence: 102)
  guest.frame
  assert(!guest.snapshot.key?('c'), 'Duplicate combat renewed expired state')
  h.inject('Bob', 'Alice', combat, kind: 'state', sequence: 104)
  guest.frame
  assert(guest.snapshot['c'] == combat['combat'], 'Next periodic combat packet did not recover packet loss')
  h.inject('Bob', 'Alice', combat.merge('g' => 2), kind: 'state', sequence: 106)
  guest.frame
  assert(!guest.snapshot.key?('c'), 'Future combat leaked into current players')
  h.inject('Bob', 'Alice', next_state.merge('g' => 2), kind: 'state', sequence: 105)
  guest.frame
  assert(guest.snapshot['c'] == combat['combat'], 'Future players failed to adopt matching pending combat')
  h.inject('Bob', 'Alice', next_state.merge('g' => 3), kind: 'state', sequence: 107)
  guest.frame
  assert(!guest.snapshot.key?('c'), 'Old combat survived a generation change')
  h.inject('Bob', 'Alice', combat.merge('g' => 2), kind: 'state', sequence: 50_000)
  guest.frame
  assert(!guest.snapshot.key?('c'), 'Stale generation combat was accepted')
  h.channels['Bob'].epoch = 'epoch2'
  guest.frame
  h.inject('Bob', 'Alice', combat.merge('g' => 3), kind: 'state', sequence: 2)
  h.inject('Bob', 'Alice', next_state.merge('g' => 3), kind: 'state', sequence: 1)
  guest.frame
  assert(guest.snapshot['c'] == combat['combat'], 'New epoch did not reset independent combat sequencing')
  h.replay.state[:professions][1] = nil
  guest.before_wait(h.replay, 'Bob')
  guest.frame
  assert(!guest.snapshot.key?('c'), 'A cleared profession inherited old combat data')
  assert(!guest.send(:valid_snapshot?, next_state['state']), 'Pending player was alive without choosing')
  h.replay.players << 'Carol'
  h.replay.state[:scores] << 0
  h.replay.state[:deaths] << 0
  h.replay.state[:professions] << nil
  guest.before_wait(h.replay, 'Bob')
  assert(guest.instance_variable_get(:@combat_state).nil?, 'Roster change retained incompatible combat')
  guest.close
  assert([:@combat_state, :@combat_at, :@combat_sequence].all? { |key| guest.instance_variable_get(key).nil? }, 'Close retained combat state')
  puts 'PASS combat cadence, guest/observer merge, strict validation, independent reorder/expiry, immutable presentation, generation/epoch/roster/close'
ensure
  h.close
end

bus = DeathmatchClientTest::NativeBus.new
now = 0.0
channels = %w[Alice Bob].to_h do |name|
  channel = GameRoomDeathmatch::Channel.new(program: DeathmatchClientTest::NativeProgram.new(bus, name),
    match: 'combat-native', owner: 'Alice', viewer: name, clock: -> { now }, members: -> { %w[Alice Bob] },
    work_factory: -> { bus.work }, event_work_factory: -> { bus.work })
  channel.enable_events('deathmatch-1', routing: :owner)
  [name, channel]
end
begin
  100.times { now += 0.04; bus.finish; channels.each_value(&:tick) }
  host, guest = channels.values_at('Alice', 'Bob')
  assert(host.connected? && guest.connected?, 'Native combat transport did not connect')
  wire = ->(n, action) { GameRoomRealtime::Protocol.encode(match: 'combat-native', epoch: host.epoch,
    sequence: n, kind: 'state', body: {'action' => action}) }
  actions = %w[snapshot loot arrows combat]
  20.times do |frame|
    actions.each_with_index { |action, index| host.send(wire.call(frame * 4 + index + 1, action)) }
  end
  guest.tick
  packets = guest.take_packets.to_a.map(&:last)
  assert(packets.map { |packet| packet['n'] }.sort == [77, 78, 79, 80], 'Native combat displaced another stream or queued unbounded packets')
  assert(packets.map { |packet| packet['d']['action'] }.sort == actions.sort, 'Native transport lost a stream')
  host.send(wire.call(84, 'combat'))
  host.send(wire.call(81, 'snapshot'))
  host.send(wire.call(83, 'arrows'))
  host.send(wire.call(82, 'loot'))
  guest.tick
  assert(guest.take_packets.to_a.map { |_, packet| packet['n'] }.sort == [81, 82, 83, 84], 'Combat high-water mark rejected reordered sibling streams')
  host.send(wire.call(84, 'combat'))
  guest.tick
  assert(guest.take_packets.empty?, 'Native combat duplicate was replayed')
  host.send(wire.call(85, 'combat'))
  guest.tick
  guest.reconnect(reason: 'test')
  assert(guest.take_packets.empty?, 'Reconnect retained pending combat')
  puts 'PASS native EventChannel: four bounded replaceable slots, independent high-water marks, duplicates and reconnect cleanup'
ensure
  channels.each_value(&:close)
end

engine = GameRoomDeathmatch::Engine.new(player_count: 2)
engine.configure_professions(%w[berserker partisan])
engine.players[0].health = 49
snapshot = engine.snapshot.reject { |key, _| key == 'c' }
snapshot['fx'] = [[1, 'poison_tick', 0, 4, 4, 1]]
2.times do |viewer|
  program = RadarProgramProbe.new
  audio = GameRoomDeathmatch::Audio.new(program)
  audio.professions = engine.professions
  audio.load
  audio.update(snapshot, viewer: viewer, paused: false, radar_paused: true)
  assert(audio.send(:listener_profession) == engine.professions[viewer], 'Missing combat erased durable profession')
  assert(program.sounds.any? { |id, loop, sound| id == 'deathmatch_heartbeat_beat' && !loop && sound.playing? } == (viewer == 0), 'Auxiliary loss changed heartbeat privacy')
  assert(program.sounds.any? { |id, _, sound| id == 'deathmatch_radar' && sound.plays > 0 } == (viewer == 1), 'Auxiliary loss changed poison tracking privacy')
  assert(!audio.send(:audible_profession_effect?, 'weapon_take', viewer, 3), 'Auxiliary loss exposed a foreign weapon cue')
  assert(audio.send(:step_range, 1) == 21.0, 'Auxiliary loss changed Partisan footsteps')
  audio.close
end
puts 'PASS missing combat does not erase replay profession, heartbeat/poison privacy, weapon eligibility or footstep distance'

client = GameRoomDeathmatch::Client.allocate
client.instance_variable_set(:@match, 'd' * 32)
client.instance_variable_set(:@epoch, 'e' * 32)
value = GameRoomDeathmatch::CombatState.encode(Array.new(8) { GameRoomDeathmatch::CombatState::LIMITS })
body = {'action' => 'combat', 'g' => GameRoomRealtime::Protocol::MAX_SEQUENCE, 'r' => 'r' * 64, 'combat' => value}
packet = client.send(:encode_packet, body, kind: 'state', sequence: GameRoomRealtime::Protocol::MAX_SEQUENCE)
assert(packet.bytesize <= GameRoomRealtime::Protocol::MAX_BYTES && JSON.parse(packet)['d'] == body, 'Maximum eight-seat combat lost data or exceeded packet cap')
puts "PASS eight-seat maximum combat values/sequence packet budget: #{packet.bytesize}/#{GameRoomRealtime::Protocol::MAX_BYTES}"
