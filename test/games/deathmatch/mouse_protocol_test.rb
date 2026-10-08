require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'

module DeathmatchMouseProtocolTest
  def self.harness
    h = DeathmatchClientTest::Harness.new(native: true, viewers: %w[Alice Bob],
      engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
    h.advance(100)
    h
  end

  def self.delay_events(h, seconds)
    worker = h.channels['Bob'].instance_variable_get(:@event_work).instance_variable_get(:@work)
    start = worker.method(:start)
    finish = worker.method(:finish)
    due = nil
    worker.define_singleton_method(:start) do |&block|
      result = start.call(&block)
      due = h.now + seconds if result
      result
    end
    worker.define_singleton_method(:finish) { finish.call if due && h.now + 0.000000001 >= due }
    ->(value) { seconds = value }
  end

  def self.kill_bob(h)
    engine = h.clients['Alice'].engine
    engine.players[0].x, engine.players[0].y, engine.players[0].angle = 5, 2, 270
    engine.players[1].x, engine.players[1].y = 2, 2
    engine.players[1].health = 7
    assert(engine.command(0, 'fire'), 'Actual host weapon refused a deterministic kill shot')
    h.advance(8)
    assert(engine.players[1].health == 0 && engine.players[1].deaths == 1, 'Actual Engine did not kill Bob')
    assert(h.clients['Alice'].context_data['deathmatch_kill'] == '1:0:1', 'Client did not drain the actual kill')
    h.commit_kill
    h.advance(210)
    assert(engine.players[1].health == 100, 'Acknowledged kill did not respawn Bob')
    assert(engine.weapon(1).id == 4 && engine.players[1].ammo == -1, 'Respawn did not restore Fists')
    assert(engine.command(1, 'weapon_previous') && engine.weapon(1).id == 0, 'Could not select the reset rifle for the stale-shot probe')
    h.advance(3)
  end
end

failures = []
checks = 0
filters = defined?(BinaryRulesLoad) ? ARGV.drop(1) : ARGV
run_case = lambda do |name, &test|
  next if filters.any? && !filters.any? { |filter| name.include?(filter) }
  begin
    test.call
    checks += 1
    puts "PASS #{name}"
  rescue StandardError => error
    failures << "#{name}: #{error.message}"
    warn "FAIL #{failures.last}"
  end
end

[90.0, 0.0].each do |initial_aim|
  run_case.call("M1 delayed shot retains mouse aim #{initial_aim} when newer movement overtakes it") do
    h = DeathmatchMouseProtocolTest.harness
    DeathmatchMouseProtocolTest.delay_events(h, 0.2)
    engine = h.clients['Alice'].engine
    engine.players[0].x, engine.players[0].y = initial_aim.zero? ? [2, 5] : [5, 2]
    engine.players[1].x, engine.players[1].y = 2, 2
    h.surfaces['Bob'].controls[:aim] = initial_aim
    h.surfaces['Bob'].controls[:fire] = true
    h.clients['Bob'].instance_variable_set(:@next_send, h.now)
    h.advance(1, seconds: 0.01)
    h.surfaces['Bob'].controls[:aim] = 0.0
    h.surfaces['Bob'].controls[:fire] = false
    h.advance(9, seconds: 0.01)
    h.surfaces['Bob'].controls[:aim] = 90.0
    h.advance(1, seconds: 0.01)
    h.surfaces['Bob'].controls[:aim] = 0.0
    h.advance(8, seconds: 0.01)
    assert(engine.players[1].angle == initial_aim + 90 && engine.players[1].ammo == 50,
      'Reproduction did not deliver the newer movement before the delayed reliable shot')
    h.advance(10, seconds: 0.01)
    assert(engine.players[0].health == 93,
      "Shot used newer mouse aim: health=#{engine.players[0].health}, facing=#{engine.players[1].angle}, ammo=#{engine.players[1].ammo}")
    assert(engine.players[1].angle == initial_aim + 90 && engine.players[1].ammo == 49,
      'Shot rewound current facing or consumed ammunition twice')
  ensure
    h&.close
  end
end

[[0.0, true], [90.0, true], [90.0, false]].each do |newer_aim, early_retry|
  run_case.call("M1 score pause preserves delayed shot with newer mouse motion #{newer_aim}, retry before shot #{early_retry}") do
    h = DeathmatchClientTest::Harness.new(native: true, players: %w[Alice Bob Carol], viewers: %w[Alice Bob Carol],
      engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
    h.advance(100)
    DeathmatchMouseProtocolTest.delay_events(h, 0.35)
    host = h.clients['Alice']
    engine = host.engine
    alice, bob, carol = engine.players
    alice.x, alice.y, alice.angle, alice.kills = 5, 2, 0, 9
    bob.x, bob.y = 2, 2
    carol.x, carol.y, carol.health = 5, 5, 7
    h.surfaces['Bob'].controls.merge!(aim: 90.0, fire: true)
    h.clients['Bob'].instance_variable_set(:@next_send, h.now)
    h.advance(1, seconds: 0.01)
    h.surfaces['Bob'].controls.merge!(aim: 0.0, fire: false)
    h.advance(8, seconds: 0.01)
    assert(bob.angle == 90 && bob.ammo == 50, 'Initial mouse aim did not overtake the delayed shot')
    host.instance_variable_set(:@next_send, h.now + 0.05)
    h.clients['Bob'].instance_variable_set(:@next_send, h.now)
    h.surfaces['Alice'].controls[:fire] = true
    h.surfaces['Bob'].controls[:aim] = newer_aim
    h.advance(1, seconds: 0.01)
    h.surfaces['Alice'].controls[:fire] = false
    h.surfaces['Bob'].controls[:aim] = 0.0
    h.advance(1, seconds: 0.01)
    assert(carol.health == 0 && host.context_data['deathmatch_kill'] == '1:0:2' && host.paused && bob.angle == 90,
      'Actual unrelated kill did not pause newer mouse motion')
    baseline_during_pause = host.instance_variable_get(:@received_aim).fetch('bob')
    session = h.native_bus.sessions['Bob']
    paused_movement = session.sent.last.first
    send_movement = session.method(:send_unreliable)
    session.define_singleton_method(:send_unreliable) { |data, to:| send_movement.call(data, to: to) if early_retry }
    h.commit_kill
    h.advance(45, seconds: 0.01)
    assert(alice.health == 93,
      "Score pause changed delayed shot aim: health=#{alice.health}, facing=#{bob.angle}, baseline=#{baseline_during_pause.inspect}")
    assert(baseline_during_pause == [0, [1, 90.0]], 'Unapplied pause motion advanced the accepted aim baseline')
    assert(bob.angle == 90 + (early_retry ? newer_aim : 0) && bob.ammo == 49,
      'Shot rewound facing or rejected movement was queued internally')
    early_retry = true
    h.advance(10, seconds: 0.01)
    assert(bob.angle == 90 + newer_aim && bob.ammo == 49, 'Fresh replacement lost paused motion or shot rewound facing')
    first_shot = session.reliable_sent.first.first
    2.times do
      h.native_bus.sessions['Alice'].deliver('Bob', paused_movement)
      h.native_bus.sessions['Alice'].deliver_event('Bob', first_shot)
    end
    h.advance(40, seconds: 0.01)
    assert(bob.angle == 90 + newer_aim && bob.ammo == 49 && alice.health == 93,
      'Pause recovery replayed movement or a duplicate reliable shot')
    bob.x, bob.y = 5, 5
    alice.x, alice.y = newer_aim.zero? ? [8, 5] : [5, 2]
    h.surfaces['Bob'].controls[:fire] = true
    h.advance(1, seconds: 0.01)
    h.surfaces['Bob'].controls[:fire] = false
    h.advance(45, seconds: 0.01)
    assert(alice.health == 86 && bob.ammo == 48 && bob.angle == 90 + newer_aim,
      'Later shot did not use the accepted current aim after pause')
    h.advance(80, seconds: 0.01)
    packets = session.reliable_sent.map { |data, _to| JSON.parse(data) }
    assert(packets.map { |packet| [packet['n'], packet.dig('d', 'command')] } == [[1, 'fire'], [2, 'fire_release'], [3, 'fire'], [4, 'fire_release']],
      'Pause recovery changed reliable sequence or queued mouse motion')
  ensure
    h&.close
  end
end

run_case.call('M1 unavailable host retries only fresh replacement movement') do
  h = DeathmatchMouseProtocolTest.harness
  host = h.clients['Alice']
  engine = host.engine
  h.surfaces['Bob'].controls[:aim] = 90.0
  h.advance(1)
  h.surfaces['Bob'].controls[:aim] = 0.0
  h.advance(5)
  h.surfaces['Bob'].controls[:aim] = 45.0
  h.clients['Bob'].instance_variable_set(:@next_send, h.now)
  h.advance(1, names: ['Bob'])
  h.surfaces['Bob'].controls[:aim] = 0.0
  packet = h.native_bus.sessions['Bob'].sent.last.first
  h.channels['Alice'].tick
  session = h.native_bus.sessions['Alice']
  session.state = :closed
  assert(!host.send(:host_ready?), 'Closed native session left the host ready')
  host.send(:receive_packets, h.now)
  assert(host.instance_variable_get(:@input_sequences)['bob'] == JSON.parse(packet)['n'],
    'Unavailable-host input did not reach the real Client receiver')
  assert(engine.players[1].angle == 90 && host.instance_variable_get(:@received_aim)['bob'] == [0, [1, 90.0]],
    'Unavailable host advanced the accepted mouse baseline')
  session.state = :open
  2.times { session.deliver('Bob', packet) }
  h.advance(1, names: ['Alice'])
  assert(engine.players[1].angle == 90, 'Rejected movement was queued internally or an old packet was retried')
  h.advance(10)
  assert(engine.players[1].angle == 135 && host.instance_variable_get(:@received_aim)['bob'] == [0, [2, 135.0]],
    'Fresh movement replacement did not apply the unapplied turn exactly once')
ensure
  h&.close
end

run_case.call('M1 disabled local input never contributes deferred mouse motion') do
  h = DeathmatchMouseProtocolTest.harness
  host, guest = h.clients.values_at('Alice', 'Bob')
  h.surfaces['Bob'].controls[:aim] = 90.0
  h.advance(1)
  h.surfaces['Bob'].controls[:aim] = 0.0
  h.advance(5)
  host.instance_variable_set(:@control_ready, false)
  h.advance(5)
  assert(host.paused && guest.paused, 'Host control pause did not reach the guest')
  3.times do
    h.surfaces['Bob'].controls.merge!(aim: 45.0, fire: true)
    h.advance(1)
  end
  assert(guest.instance_variable_get(:@aim) == [1, 90.0] && guest.instance_variable_get(:@event_sequence) == 0,
    'Disabled local mouse input entered cumulative aim or the reliable lane')
  host.instance_variable_set(:@control_ready, true)
  h.advance(10)
  assert(host.engine.players[1].angle == 90 && host.engine.players[1].ammo == 50,
    'Resuming local input replayed disabled mouse motion or fire')
  h.surfaces['Bob'].controls[:aim] = 15.0
  h.advance(1)
  h.surfaces['Bob'].controls[:aim] = 0.0
  h.advance(10)
  assert(host.engine.players[1].angle == 105, 'Fresh mouse input failed after the local pause')
ensure
  h&.close
end

run_case.call('M2 first respawn aim rejected by Engine release guard remains retryable') do
  h = DeathmatchMouseProtocolTest.harness
  host = h.clients['Alice']
  engine = host.engine
  alice, bob = engine.players
  h.surfaces['Bob'].controls[:aim] = 90.0
  h.advance(1)
  h.surfaces['Bob'].controls[:aim] = 0.0
  h.advance(5)
  alice.x, alice.y, alice.angle = 5, 2, 270
  bob.x, bob.y, bob.health = 2, 2, 7
  assert(engine.command(0, 'fire') && bob.health == 0 && bob.deaths == 1, 'Actual Engine did not kill Bob')
  h.advance(1, names: ['Alice'])
  h.commit_kill
  850.times do
    h.advance(1, seconds: 0.01, names: ['Alice'])
    break if bob.health > 0
  end
  assert(bob.health == 100 && !engine.aim(1, 0), 'Respawn did not retain its real Engine release guard')
  facing = bob.angle
  h.advance(1, seconds: 0.01, names: ['Bob'])
  h.surfaces['Bob'].controls.merge!(aim: 15.0, fire: true)
  h.clients['Bob'].instance_variable_set(:@next_send, h.now)
  h.advance(1, seconds: 0.01, names: ['Bob'])
  h.surfaces['Bob'].controls.merge!(aim: 0.0, fire: false)
  h.advance(1, seconds: 0.01, names: ['Bob'])
  h.advance(1, seconds: 0.01, names: ['Alice'])
  assert(bob.angle == facing && bob.ammo == -1 && engine.weapon(1).id == 4 && host.instance_variable_get(:@event_sequences)['bob'] == 2,
    'First new-life aim or shot bypassed the Engine release guard')
  assert(host.instance_variable_get(:@received_aim)['bob'] == [0, [1, 90.0]],
    'Rejected new-life aim replaced the last accepted life baseline')
  h.advance(10)
  assert((bob.angle - (facing + 15) % 360).abs < 0.000001 && bob.ammo == -1,
    'Fresh replacement lost first new-life aim or replayed rejected fire')
  assert(engine.command(1, 'weapon_previous') && engine.weapon(1).id == 0, 'Could not select the reset rifle after neutral input released the guard')
  h.advance(3)
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(1)
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(10)
  assert((bob.angle - (facing + 15) % 360).abs < 0.000001 && bob.ammo == 49,
    'Later new-life shot applied cumulative aim twice or remained blocked')
  packets = h.native_bus.sessions['Bob'].reliable_sent.map { |data, _to| JSON.parse(data) }
  assert(packets.map { |packet| [packet['n'], packet.dig('d', 'command'), packet.dig('d', 'life'), packet.dig('d', 'aim')] } ==
    [[1, 'fire', 1, [1, 15.0]], [2, 'fire_release', 1, [1, 15.0]], [3, 'fire', 1, [1, 15.0]], [4, 'fire_release', 1, [1, 15.0]]], "Respawn reset reliable sequencing or retained old-life cumulative motion: #{packets.map { |packet| [packet['n'], packet.dig('d', 'command'), packet.dig('d', 'life'), packet.dig('d', 'aim')] }.inspect}")
ensure
  h&.close
end

run_case.call('M2 lost pre-death mouse motion does not rotate the next life without fresh aim') do
  h = DeathmatchMouseProtocolTest.harness
  engine = h.clients['Alice'].engine
  session = h.native_bus.sessions['Bob']
  session.drop = true
  h.surfaces['Bob'].controls[:aim] = 90.0
  h.advance(1)
  h.surfaces['Bob'].controls[:aim] = 0.0
  h.advance(4)
  assert(engine.players[1].angle == 0, 'Blocked pre-death mouse input reached the host')
  stale_movement = session.sent.last.first
  DeathmatchMouseProtocolTest.kill_bob(h)
  facing = engine.players[1].angle
  2.times { h.native_bus.sessions['Alice'].deliver('Bob', stale_movement) }
  h.advance(1, names: ['Alice'])
  assert(engine.players[1].angle == facing, 'A delayed old-life movement packet changed respawn facing')
  session.drop = false
  h.advance(10)
  assert((engine.players[1].angle - facing).abs < 0.000001,
    "Pre-death aim rotated the next life: expected=#{facing}, actual=#{engine.players[1].angle}")
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(1)
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(5)
  fire = JSON.parse(session.reliable_sent.last.first)['d']
  assert(fire['life'] == 1 && fire['aim'] == [0, 0.0] && engine.players[1].ammo == 49 && engine.players[1].angle == facing,
    'First shot of the new life reused an unseen old-life mouse baseline')
ensure
  h&.close
end

[0.0, 90.0].each do |initial_aim|
  run_case.call("M2 queued pre-death shot #{initial_aim} cannot fire in the next life") do
    h = DeathmatchMouseProtocolTest.harness
    engine = h.clients['Alice'].engine
    sender = h.native_bus.sessions['Bob']
    sender.drop = true
    h.surfaces['Bob'].controls[:aim] = initial_aim
    h.surfaces['Bob'].controls[:fire] = true
    h.advance(1, seconds: 0.01)
    h.surfaces['Bob'].controls[:aim] = 0.0
    h.surfaces['Bob'].controls[:fire] = false
    DeathmatchMouseProtocolTest.kill_bob(h)
    facing = engine.players[1].angle
    old_packets = sender.reliable_sent.map(&:first)
    parsed = old_packets.map { |data| JSON.parse(data) }
    assert(parsed.any? { |packet| packet.dig('d', 'command') == 'fire' && packet.dig('d', 'life') == 0 }, 'No actual old-life fire entered the native relay')
    previous_sequence = parsed.map { |packet| packet['n'] }.max
    sender.drop = false
    2.times { old_packets.each { |data| h.native_bus.sessions['Alice'].deliver_event('Bob', data) } }
    h.advance(5)
    assert(engine.players[1].ammo == 50 && engine.players[1].angle == facing,
      "Old reliable shot entered the next life: ammo=#{engine.players[1].ammo}, facing=#{engine.players[1].angle}")
    h.surfaces['Bob'].controls[:aim] = 15.0
    h.surfaces['Bob'].controls[:fire] = true
    h.advance(1)
    h.surfaces['Bob'].controls[:aim] = 0.0
    h.surfaces['Bob'].controls[:fire] = false
    h.advance(6)
    assert((engine.players[1].angle - (facing + 15) % 360).abs < 0.000001 && engine.players[1].ammo == 49,
      'Fresh life aim or fire retained the previous life baseline')
    packet = sender.reliable_sent.map { |data, _| JSON.parse(data) }.select { |value| value.dig('d', 'command') == 'fire' }.last
    assert(packet['n'] == previous_sequence + 1 && packet['d']['life'] == 1 && packet['d']['aim'] == [1, 15.0],
      'Life reset the reliable lane sequence or failed to reset cumulative aim')
  ensure
    h&.close
  end
end

run_case.call('M1 reliable-first shot survives lost movement and a later cumulative replacement') do
  h = DeathmatchMouseProtocolTest.harness
  engine = h.clients['Alice'].engine
  engine.players[0].x, engine.players[0].y = 5, 2
  engine.players[1].x, engine.players[1].y = 2, 2
  session = h.native_bus.sessions['Bob']
  movement = []
  session.define_singleton_method(:send_unreliable) { |data, to:| movement << data }
  h.surfaces['Bob'].controls[:aim] = 90.0
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(1)
  h.surfaces['Bob'].controls[:aim] = 0.0
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(3)
  assert(engine.players[0].health == 93 && engine.players[1].angle == 90 && engine.players[1].ammo == 49,
    'Reliable-first shot needed a movement packet to aim')
  old_movement = movement.last
  h.surfaces['Bob'].controls[:aim] = 90.0
  h.advance(1)
  h.surfaces['Bob'].controls[:aim] = 0.0
  h.advance(3)
  host = h.native_bus.sessions['Alice']
  host.deliver('Bob', movement.last)
  h.advance(10)
  assert(engine.players[1].angle == 180, 'Latest cumulative replacement lost motion')
  2.times do
    host.deliver('Bob', old_movement)
    host.deliver_event('Bob', session.reliable_sent.first.first)
  end
  h.advance(10)
  assert(engine.players[1].angle == 180 && engine.players[1].ammo == 49 && engine.players[0].health == 93,
    'Delayed duplicates rewound aim or fired twice')
  assert(movement.all? { |data| JSON.parse(data).dig('d', 'i').length == 3 }, 'Movement no longer has exactly three axes')
  assert(session.reliable_sent.map { |data, _| JSON.parse(data).dig('d', 'command') } == %w[fire fire_release], 'Mouse motion added traffic beyond fire and release')
ensure
  h&.close
end

run_case.call('M1 reload and fire retain one ordered EventChannel lane with newer mouse movement') do
  h = DeathmatchMouseProtocolTest.harness
  DeathmatchMouseProtocolTest.delay_events(h, 0.2)
  engine = h.clients['Alice'].engine
  engine.players[1].ammo = 49
  h.surfaces['Bob'].controls.merge!(aim: 90.0, fire: true, commands: ['reload'])
  h.clients['Bob'].instance_variable_set(:@next_send, h.now)
  h.advance(1, seconds: 0.01)
  h.surfaces['Bob'].controls.merge!(aim: 0.0, fire: false)
  h.advance(9, seconds: 0.01)
  h.surfaces['Bob'].controls[:aim] = 90.0
  h.advance(1, seconds: 0.01)
  h.surfaces['Bob'].controls[:aim] = 0.0
  h.advance(40, seconds: 0.01)
  commands = h.native_bus.sessions['Bob'].reliable_sent.map { |data, _to| JSON.parse(data).dig('d', 'command') }
  assert(commands == %w[reload fire], 'Reload and fire did not share the ordered reliable FIFO')
  assert(engine.players[1].ammo == 49 && engine.players[1].reload_left > 0 && engine.players[1].angle == 180,
    'Shot bypassed host reload validation or rewound current mouse aim')
ensure
  h&.close
end

run_case.call('host-local aim and shot use the same frame without a network command') do
  h = DeathmatchMouseProtocolTest.harness
  engine = h.clients['Alice'].engine
  engine.players[0].x, engine.players[0].y = 2, 2
  engine.players[1].x, engine.players[1].y = 5, 2
  h.surfaces['Alice'].controls.merge!(aim: 90.0, fire: true)
  h.advance(1)
  h.surfaces['Alice'].controls.merge!(aim: 0.0, fire: false)
  h.advance(5)
  assert(engine.players[0].angle == 90 && engine.players[0].ammo == 49 && engine.players[1].health == 93,
    'Local owner shot lost same-frame mouse aiming')
  assert(h.clients['Alice'].instance_variable_get(:@event_sequence) == 0, 'Owner-local aiming queued reliable work')
ensure
  h&.close
end

run_case.call('life and old fire-field guards reject malformed packets through real EventChannel') do
  h = DeathmatchMouseProtocolTest.harness
  engine = h.clients['Alice'].engine
  bob = h.clients['Bob']
  input = JSON.parse(h.native_bus.sessions['Bob'].sent.last.first)['d']
  fire = {'action' => 'command', 'command' => 'fire', 'g' => input['g'], 'r' => input['r'],
    'aim' => [1, 90], 'life' => 0}
  invalid = [fire.reject { |key, _| key == 'life' }, fire.reject { |key, _| key == 'aim' },
    fire.reject { |key, _| %w[aim life].include?(key) }, fire.merge('life' => -1),
    fire.merge('life' => 1), fire.merge('life' => '0'), fire.merge('life' => 0.0),
    fire.merge('g' => 0), fire.merge('r' => 'old'), fire.merge('fi' => 1), fire.merge('fr' => true)]
  invalid.each do |body|
    bob.send(:emit_event, body)
    h.advance(10)
  end
  assert(engine.players[1].ammo == 50 && engine.players[1].angle == 0, 'Invalid fire or life changed combat state')
  movement = input.merge('aim' => [1, 90], 'life' => 0)
  bad_movement = [movement.merge('i' => [0, 0, 0, true]), movement.merge('fi' => 1),
    movement.merge('fr' => true), movement.merge('life' => 1), movement.merge('life' => '0'),
    movement.reject { |key, _| key == 'life' }, movement.merge('g' => 0), movement.merge('r' => 'old')]
  bad_movement.each do |body|
    sequence = bob.instance_variable_get(:@sequence) + 1
    bob.instance_variable_set(:@sequence, sequence)
    h.channels['Bob'].send(bob.send(:encode_packet, body, kind: 'input', sequence: sequence))
    h.advance(2)
  end
  assert(engine.players[1].ammo == 50 && engine.players[1].angle == 0, 'Invalid movement applied mouse aim or fired')
  bob.send(:emit_event, fire)
  h.advance(2)
  assert(engine.players[1].ammo == 49 && engine.players[1].angle == 90, 'Invalid packets poisoned valid life traffic')
  bob.send(:emit_event, fire)
  h.advance(2)
  assert(engine.players[1].ammo == 49, 'Mouse offset bypassed the authoritative weapon cooldown')
ensure
  h&.close
end

run_case.call('Engine shot offset leaves facing untouched and rejects invalid values') do
  engine = GameRoomDeathmatch::Engine.new(player_count: 2)
  engine.step(1.0).step(1.0)
  shooter, victim = engine.players
  shooter.x, shooter.y, shooter.angle = 2, 2, 180
  victim.x, victim.y = 5, 2
  writes = []
  setter = shooter.method(:angle=)
  shooter.define_singleton_method(:angle=) { |value| writes << value; setter.call(value) }
  [nil, '90', Float::NAN, Float::INFINITY, -361, 361].each do |invalid|
    assert(!engine.command(0, 'fire', aim_offset: invalid), 'Invalid per-shot mouse offset was accepted')
  end
  assert(engine.command(0, 'fire', aim_offset: -90), 'Valid shot offset was rejected')
  assert(victim.health == 93 && shooter.ammo == 49 && shooter.angle == 180 && writes.empty?,
    'Per-shot offset missed or temporarily mutated the player facing')
end

puts "Deathmatch mouse protocol: #{checks} passed, #{failures.length} failed"
raise 'No matching mouse protocol tests were run' if checks.zero? && failures.empty?
raise failures.join("\n") unless failures.empty?
