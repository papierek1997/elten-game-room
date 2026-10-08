require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'

[0.0, 90.0].each do |initial_aim|
  h = DeathmatchClientTest::Harness.new(native: true, viewers: %w[Alice Bob],
    engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
  begin
    h.advance(100)
    host, guest = h.clients.values_at('Alice', 'Bob')
    engine = host.engine
    alice, bob = engine.players
    session = h.native_bus.sessions['Bob']
    session.drop = true
    h.surfaces['Bob'].controls.merge!(aim: initial_aim, commands: ['jump'])
    h.advance(1)
    h.surfaces['Bob'].controls[:aim] = 0.0
    h.advance(3)
    stale = session.reliable_sent.last.first
    assert(bob.jump_left.zero? && bob.angle.zero?, 'Dropped pre-death jump reached the host')
    alice.x, alice.y, alice.angle = 3.0, 2.0, 0.0
    bob.x, bob.y, bob.health = 3.0, 5.0, 7
    assert(engine.command(0, 'fire') && bob.health.zero?, 'Stale jump test did not create an actual death')
    h.advance(1)
    h.commit_kill
    h.advance(210)
    assert(bob.health == 100 && guest.snapshot['p'][1][9] == 1, 'Kill did not respawn and synchronize the next life')
    facing = bob.angle
    2.times { h.native_bus.sessions['Alice'].deliver_event('Bob', stale) }
    h.advance(3)
    assert(bob.jump_left.zero? && bob.angle == facing, 'A stale pre-death jump entered the next life')
    session.drop = false
    h.surfaces['Bob'].controls[:commands] = ['jump']
    h.advance(3)
    fresh = JSON.parse(session.reliable_sent.last.first)
    assert(bob.jump_left > 0 && bob.angle == facing, 'Fresh-life jump failed or replayed pre-death aim')
    assert(fresh['n'] == 2 && fresh.dig('d', 'life') == 1 && fresh.dig('d', 'aim') == [0, 0.0], 'Respawn reset reliable sequencing or retained the old cumulative aim')
    puts "PASS actual death/respawn rejects delayed duplicate pre-death jump with aim #{initial_aim}; new life keeps ordered sequencing"
  ensure
    h.close
  end
end

h = DeathmatchClientTest::Harness.new(native: true, viewers: %w[Alice Bob Watcher],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(100)
  host, guest = h.clients.values_at('Alice', 'Bob')
  engine = host.engine
  input = JSON.parse(h.native_bus.sessions['Bob'].sent.last.first)['d']
  jump = {'action' => 'command', 'command' => 'jump', 'g' => input['g'], 'r' => input['r'], 'aim' => [0, 0.0], 'life' => 0}
  invalid = [jump.reject { |k, _| k == 'aim' }, jump.reject { |k, _| k == 'life' },
    jump.reject { |k, _| %w[aim life].include?(k) }, jump.merge('life' => -1), jump.merge('life' => 1),
    jump.merge('life' => '0'), jump.merge('life' => 0.0), jump.merge('g' => 0), jump.merge('r' => 'old'),
    jump.merge('aim' => [0, 360]), jump.merge('aim' => [-1, 0]), jump.merge('aim' => [1, '90']),
    jump.merge('seat' => 0), jump.merge('player' => 'Alice')]
  invalid.each do |body|
    guest.send(:emit_event, body)
    h.advance(3)
    assert(engine.players.all? { |p| p.jump_left.zero? && p.jump_cooldown.zero? }, 'Malformed jump changed combat state')
  end
  h.clients['Watcher'].send(:emit_event, jump)
  h.advance(3)
  wire = guest.send(:encode_packet, jump, kind: 'event', sequence: 1)
  h.native_bus.sessions['Alice'].deliver_event('Mallory', wire)
  h.advance(3)
  assert(engine.players.all? { |p| p.jump_left.zero? }, 'Observer or unauthenticated sender jumped')
  h.surfaces['Bob'].controls.merge!(aim: 90.0, commands: ['jump'])
  h.advance(1)
  h.surfaces['Bob'].controls[:aim] = 0.0
  h.advance(3)
  assert(engine.players[1].jump_left > 0 && engine.players[1].angle == 90, 'Valid jump after invalid traffic lost or doubled same-frame aim')
  h.surfaces['Bob'].controls[:commands] = ['jump']
  h.advance(3)
  assert(engine.snapshot['fx'].count { |fx| fx[1] == 'jump' } == 1, 'A new reliable sequence bypassed airborne cooldown')
  puts 'PASS real EventChannel sender/seat authentication, required life/aim tuple, numeric/schema guards and cumulative aim deduplication'
ensure
  h.close
end

h = DeathmatchClientTest::Harness.new(native: true, players: %w[Alice Bob Carol], viewers: %w[Alice Bob Carol],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(100)
  host, guest = h.clients.values_at('Alice', 'Bob')
  engine = host.engine
  alice, bob, carol = engine.players
  alice.x, alice.y, alice.kills = 3.0, 2.0, 9
  carol.x, carol.y, carol.health = 3.0, 5.0, 7
  assert(engine.command(0, 'fire') && carol.health.zero?, 'Pause test did not produce an actual unrelated winning kill')
  h.advance(5)
  assert(host.paused && guest.paused, 'Pending score did not pause clients')
  input = JSON.parse(h.native_bus.sessions['Bob'].sent.last.first)['d']
  jump = {'action' => 'command', 'command' => 'jump', 'g' => input['g'], 'r' => input['r'], 'aim' => [0, 0.0], 'life' => 0}
  guest.send(:emit_event, jump)
  h.advance(3)
  rejected = h.native_bus.sessions['Bob'].reliable_sent.last.first
  assert(bob.jump_left.zero?, 'A reliable jump bypassed pending-kill pause')
  before = guest.instance_variable_get(:@event_sequence)
  h.surfaces['Bob'].controls[:commands] = ['jump']
  h.advance(3)
  assert(guest.instance_variable_get(:@event_sequence) == before, 'Paused local input queued a jump')
  h.commit_kill
  h.advance(5)
  h.native_bus.sessions['Alice'].deliver_event('Bob', rejected)
  h.advance(3)
  assert(bob.jump_left.zero?, 'Resume replayed a pause-rejected jump')
  h.surfaces['Bob'].controls[:commands] = ['jump']
  h.advance(3)
  assert(bob.jump_left > 0, 'Fresh jump remained blocked after pause')
  host.instance_variable_set(:@control_ready, false)
  left = bob.jump_left
  h.advance(30)
  assert(bob.jump_left == left, 'Control pause consumed airborne time')
  host.instance_variable_set(:@control_ready, true)
  h.advance(30)
  assert(bob.jump_left.zero? && engine.snapshot['fx'].count { |fx| fx[1] == 'land' && fx[2] == 1 } == 1, 'Resume failed to land exactly once')
  puts 'PASS actual pending-kill pause rejects/discards jump requests; control pause freezes flight and resume lands once'
ensure
  h.close
end
