require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/presents'
require_relative '../../../lib/deathmatch/doors'

module DeathmatchLootTest
  MAP = GameRoomDeathmatch::Maps.all.max_by { |map| GameRoomDeathmatch::Presents.count(map) }
  class Engine < DeathmatchClientTest::Engine
    def initialize(**args)
      super
      @map = args[:map]
    end
    def snapshot
      super.merge('d' => GameRoomDeathmatch::Doors.new(@map).state,
        'l' => '00000' * GameRoomDeathmatch::Presents.count(@map))
    end
  end
  def self.harness(**args)
    DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob], options: {'map' => MAP.id},
      engine_factory: ->(**options) { Engine.new(**options) }, **args)
  end

  def self.native_harness(map)
    h = DeathmatchClientTest::Harness.new(native: true, players: %w[Alice Bob Carol Dave Eve Frank Grace Heidi],
      viewers: [], options: {'map' => map.id})
    %w[Alice Bob].each do |name|
      h.members << name
      h.programs[name] = DeathmatchClientTest::NativeProgram.new(h.native_bus, name)
      h.audios[name], h.surfaces[name], h.forms[name] = DeathmatchClientTest::Audio.new, DeathmatchClientTest::Surface.new, DeathmatchClientTest::Form.new
      client = GameRoomDeathmatch::Client.new(h.programs[name], GameRoomGames::Deathmatch.new, clock: -> { h.now }, audio: h.audios[name],
        channel_factory: ->(**args) { h.channels[name] = GameRoomDeathmatch::Channel.new(**args,
          work_factory: -> { h.native_bus.work }, event_work_factory: -> { h.native_bus.work }) })
      client.bind_screen(session_id: 300, table_id: 20, owner: 'Alice', viewer: name, members: -> { h.members })
      client.start
      client.before_wait(h.replay, name)
      client.attach_view(h.forms[name], h.surfaces[name])
      h.clients[name] = client
    end
    h
  end
end

h = DeathmatchLootTest.harness
begin
  h.advance(5)
  host, guest = h.clients.values_at('Alice', 'Bob')
  packets = h.channels['Alice'].sent.map { |data| JSON.parse(data) }
  loot = packets.select { |packet| packet.dig('d', 'action') == 'loot' }
  states = packets.select { |packet| packet.dig('d', 'action') == 'snapshot' }
  assert(!loot.empty?, 'Host never sent the separate replaceable loot stream')
  assert(loot.length == states.length && h.channels['Alice'].event_sent.empty?, 'Loot used reliable traffic or a different cadence')
  assert(packets.map { |packet| packet['n'] }.uniq.length == packets.length, 'Loot and players reused a global packet sequence')
  assert(states.all? { |packet| !packet['d']['state'].key?('l') && packet['d']['state']['d'] == host.snapshot['d'] }, 'Player wire snapshots lost doors or retained oversized loot')
  assert(h.channels['Alice'].sent.all? { |data| data.bytesize <= GameRoomRealtime::Protocol::MAX_BYTES }, 'Loot stream exceeded MAX_BYTES')
  assert(guest.snapshot['l'] == host.snapshot['l'] && guest.snapshot['d'] == host.snapshot['d'], 'Guest failed to merge loot and door state')
  assert(h.audios['Bob'].updates.last[0]['l'] == host.snapshot['l'], 'Guest audio did not receive loot')
  puts 'PASS separate bounded replaceable loot packets, global sequence, doors and guest presentation'
ensure
  h.close
end

h = DeathmatchLootTest.harness
begin
  h.advance(5)
  guest = h.clients['Bob']
  h.channels['Alice'].drop = true
  bodies = h.channels['Alice'].sent.map { |data| JSON.parse(data)['d'] }
  state = bodies.find { |body| body['action'] == 'snapshot' }
  loot = bodies.find { |body| body['action'] == 'loot' }
  before = guest.snapshot
  invalid = [loot.merge('g' => 0), loot.merge('g' => '1'), loot.merge('r' => 'old'),
    loot.merge('extra' => 1), loot.merge('loot' => nil), loot.merge('loot' => []),
    loot.merge('loot' => 'é' * 320), loot.merge('loot' => 'z' * loot['loot'].length),
    loot.merge('loot' => loot['loot'] + '00000'), loot.merge('loot' => loot['loot'][0...-1])]
  invalid.each do |body|
    h.inject('Bob', 'Alice', body, kind: 'state', sequence: 50_000)
    guest.frame
    assert(guest.snapshot.equal?(before), 'Malformed loot changed the accepted snapshot')
  end
  [['Mallory', nil, nil], ['Bob', nil, nil], ['Alice', 'old', nil], ['Alice', nil, 'other']].each do |sender, epoch, match|
    h.inject('Bob', sender, loot, kind: 'state', sequence: 50_000, epoch: epoch, match: match)
    guest.frame
    assert(guest.snapshot.equal?(before), 'Unauthenticated loot changed the accepted snapshot')
  end
  next_state = Marshal.load(Marshal.dump(state))
  next_state['state']['p'][0][0] += 1
  h.inject('Bob', 'Alice', loot, kind: 'state', sequence: 102)
  h.inject('Bob', 'Alice', next_state, kind: 'state', sequence: 101)
  guest.frame
  assert(guest.snapshot['p'][0][0] == next_state['state']['p'][0][0], 'Loot overtaking players poisoned the player high-water mark')
  assert(guest.snapshot['l'] == loot['loot'], 'Reordered valid loot was lost')
  retained = guest.snapshot
  h.now += 1.9
  h.inject('Bob', 'Alice', next_state, kind: 'state', sequence: 103)
  guest.frame
  assert(guest.snapshot['l'] == loot['loot'], 'Fresh loot disappeared before its independent timeout')
  h.now += 0.11
  guest.frame
  assert(!guest.paused && !guest.snapshot.key?('l') && h.channels['Bob'].reasons.empty?, 'Stale loot froze fresh players or kept playing beacons')
  assert(retained['l'] == loot['loot'], 'Loot expiry mutated an already presented snapshot')
  h.inject('Bob', 'Alice', loot, kind: 'state', sequence: 102)
  guest.frame
  assert(!guest.snapshot.key?('l'), 'Duplicate loot refreshed expired beacons')
  h.inject('Bob', 'Alice', loot.merge('g' => 2), kind: 'state', sequence: 106)
  guest.frame
  assert(!guest.snapshot.key?('l'), 'Future-generation loot leaked into old-generation players')
  h.inject('Bob', 'Alice', next_state.merge('g' => 2), kind: 'state', sequence: 105)
  guest.frame
  assert(guest.snapshot['l'] == loot['loot'], 'Matching future player generation failed to adopt pending loot')
  h.inject('Bob', 'Alice', next_state.merge('g' => 3), kind: 'state', sequence: 107)
  guest.frame
  assert(!guest.snapshot.key?('l'), 'Old-generation loot survived player generation change')
  h.channels['Bob'].epoch = 'epoch2'
  guest.frame
  assert(!guest.snapshot.key?('l'), 'Old epoch retained loot')
  h.inject('Bob', 'Alice', loot.merge('g' => 3), kind: 'state', sequence: 2)
  h.inject('Bob', 'Alice', next_state.merge('g' => 3), kind: 'state', sequence: 1)
  guest.frame
  assert(guest.snapshot['l'] == loot['loot'], 'New epoch did not reset independent loot sequencing')
  h.replay.players << 'Carol'
  h.replay.state[:scores] << 0
  h.replay.state[:deaths] << 0
  guest.before_wait(h.replay, 'Bob')
  assert(guest.instance_variable_get(:@loot_state).nil?, 'Roster extension kept incompatible pending loot')
  guest.close
  assert([:@loot_state, :@loot_at, :@loot_sequence].all? { |key| guest.instance_variable_get(key).nil? }, 'Close retained loot state')
  puts 'PASS loot validation, independent reorder guards, immutable expiry, generation/epoch/roster and close'
ensure
  h.close
end

assert(defined?(GameRoomDeathmatch::Channel), 'Deathmatch has no transport separating replaceable loot from player snapshots')
GameRoomDeathmatch::Maps.all.each do |map|
  next unless GameRoomDeathmatch::Doors.new(map).definitions.length > 8
  h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob], options: {'map' => map.id})
  begin
    h.advance(5)
    client = h.clients['Bob']
    state = Marshal.load(Marshal.dump(client.snapshot))
    state['p'].map! { |row| row.first(10) + [0.0, 0.0, 12, 2_147_483_647, 8191] }
    state['p'][0][3], state['p'][0][4] = 2_147_483_647, 100
    doors = GameRoomDeathmatch::Doors.new(map)
    state['d'] = doors.state
    state['l'] = '00000' * GameRoomDeathmatch::Presents.count(map)
    assert(client.send(:valid_snapshot?, state), 'Valid weapon inventory, health or maximum ammunition was rejected')
    [3, 4, 12, 13, 14].each do |index|
      invalid = {3 => [-1, 2_147_483_648], 4 => [-1, 101], 12 => [-1, 17], 13 => [-1, 0, 2_147_483_648], 14 => [-1, 131072, 0]}.fetch(index) + [nil, '1', 1.5]
      invalid.each do |value|
        bad = Marshal.load(Marshal.dump(state))
        bad['p'][0][index] = value
        assert(!client.send(:valid_snapshot?, bad), "Malformed inventory column #{index} accepted #{value.inspect}")
      end
    end
    state['p'][0][12], state['p'][0][4], state['p'][0][13] = 4, -1, -1
    assert(client.send(:valid_snapshot?, state), 'Melee sentinel ammunition or clips was rejected')
    effects = [['door_open', doors.definitions.length - 1], ['door_close', 8], ['health_take', nil],
      ['weapon_take', 12], ['ammo_take', 12], ['weapon_draw', 12], ['loot_spawn', 0],
      ['shot_12', 1], ['reload_10', nil], ['empty_11', nil], ['swing_9', nil]]
    effects.each do |kind, target|
      next if kind == 'loot_spawn' && GameRoomDeathmatch::Presents.count(map).zero?
      state['fx'] = [[1, kind, 0, state['p'][0][0], state['p'][0][1], target]]
      assert(client.send(:valid_snapshot?, state), "Valid typed effect #{kind} was rejected")
    end
    [['door_open', doors.definitions.length], ['health_take', 0], ['weapon_take', 17],
      ['weapon_draw', nil], ['loot_spawn', GameRoomDeathmatch::Presents.count(map)],
      ['shot_17', 1], ['shot_01', 1], ['shot_-1', 1], ['shot_12', 12]].each do |kind, target|
      state['fx'] = [[1, kind, 0, state['p'][0][0], state['p'][0][1], target]]
      assert(!client.send(:valid_snapshot?, state), "Invalid typed effect #{kind}/#{target} was accepted")
    end
    state['fx'] = []
    [nil, '', 'z' * doors.state.length, doors.state + '0'].each do |value|
      assert(!client.send(:valid_snapshot?, state.merge('d' => value)), 'Malformed compact doors were accepted')
    end
    puts 'PASS fifteen-field weapon inventory, melee sentinels, door and weapon-specific effect bounds'
  ensure
    h.close
  end
  break
end

bus = DeathmatchClientTest::NativeBus.new
now = 0.0
channels = %w[Alice Bob].to_h do |name|
  channel = GameRoomDeathmatch::Channel.new(program: DeathmatchClientTest::NativeProgram.new(bus, name),
    match: 'loot-native', owner: 'Alice', viewer: name, clock: -> { now }, members: -> { %w[Alice Bob] },
    work_factory: -> { bus.work }, event_work_factory: -> { bus.work })
  channel.enable_events('deathmatch-1', routing: :owner)
  [name, channel]
end
begin
  100.times { now += 0.04; bus.finish; channels.each_value(&:tick) }
  host, guest = channels.values_at('Alice', 'Bob')
  assert(host.connected? && guest.connected?, 'Native loot transport did not connect')
  wire = ->(n, action) { GameRoomRealtime::Protocol.encode(match: 'loot-native', epoch: host.epoch,
    sequence: n, kind: 'state', body: {'action' => action}) }
  10.times { |index| host.send(wire.call(index * 2 + 1, 'snapshot')); host.send(wire.call(index * 2 + 2, 'loot')) }
  guest.tick
  packets = guest.take_packets.to_a
  assert(packets.map { |_, p| p['n'] }.sort == [19, 20], 'Native Channel replaced players with loot or accumulated an unbounded FIFO')
  host.send(wire.call(22, 'loot'))
  host.send(wire.call(21, 'snapshot'))
  guest.tick
  assert(guest.take_packets.to_a.map { |_, p| p['n'] }.sort == [21, 22], 'Native high-water mark dropped reordered player state after loot')
  host.send(wire.call(22, 'loot'))
  host.send(wire.call(21, 'snapshot'))
  guest.tick
  assert(guest.take_packets.empty?, 'Native stream replayed duplicate packets')
  host.send(wire.call(24, 'loot'))
  guest.tick
  guest.reconnect(reason: 'test')
  assert(guest.take_packets.empty?, 'Reconnect retained buffered loot')
  puts 'PASS real EventChannel transport: two bounded replaceable slots, independent high-water marks and reconnect cleanup'
ensure
  channels.each_value(&:close)
end

[DeathmatchLootTest::MAP, GameRoomDeathmatch::Maps.all.max_by { |map| GameRoomDeathmatch::Doors.new(map).definitions.length }].uniq.each do |map|
  h = DeathmatchLootTest.native_harness(map)
  begin
    h.advance(100)
    host, guest = h.clients.values_at('Alice', 'Bob')
    assert(guest.snapshot && guest.snapshot['p'].length == 8 && guest.snapshot['p'].all? { |row| row.length == 15 }, 'Real eight-player Engine snapshot did not survive the production transport')
    host.engine.presents.advance(31)
    door = host.engine.doors.definitions.first
    host.engine.doors.enter(door[:x], door[:y]) if door
    host.engine.players.each { |p| p.kills = p.deaths = 1_000_000 }
    h.advance(4)
    assert(guest.snapshot['l'] == host.snapshot['l'] && guest.snapshot['d'] == host.snapshot['d'], 'Real present spawn or door-open state was lost across native transport')
    assert(h.native_bus.sessions['Alice'].sent.all? { |data, _| data.bytesize <= GameRoomRealtime::Protocol::MAX_BYTES }, 'Real eight-player/loot/door traffic exceeded 1100 bytes')
    assert(h.native_bus.sessions['Alice'].reliable_sent.to_a.empty?, 'Real host queued world snapshots as reliable RPCs')
    puts "PASS actual Engine/native transport eight seats, full loot and doors: #{map.id}"
  ensure
    h.close
  end
end
