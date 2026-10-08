native_controls = ARGV.delete('--native')
require_relative '../../support/background_help_native' if native_controls
require_relative '../../support/deathmatch_client'

assert(defined?(GameRoomDeathmatch::Client), 'Deathmatch Client is not implemented')
h = DeathmatchClientTest::Harness.new(native: true)
h.advance(100)
worker = h.channels['Alice'].instance_variable_get(:@event_work).instance_variable_get(:@work)
worker.define_singleton_method(:finish) do
  unless @delayed_operation.equal?(@operation)
    @delayed_operation, @finish_at = @operation, h.now + 0.12
  end
  super() if h.now >= @finish_at
end
epoch = h.channels['Alice'].epoch
h.surfaces['Alice'].controls[:forward] = 1
max_queue = max_lag = 0
900.times do
  h.advance(seconds: 0.02)
  max_queue = [max_queue, h.channels['Alice'].instance_variable_get(:@event_outbox).length].max
  max_lag = [max_lag, (h.clients['Alice'].engine.players[0].y - h.clients['Bob'].snapshot['p'][0][1]).abs].max
end
assert(max_queue == 0, "continuous snapshots accumulated #{max_queue} reliable RPCs")
assert(max_lag < 0.15, "replaceable snapshots lagged moving host by #{max_lag}")
assert(h.channels['Alice'].epoch == epoch && h.clients.values.none?(&:paused), 'slow RPC forced snapshot reconnect or pause')
assert(h.native_bus.sessions['Alice'].sent.any? { |data, _| JSON.parse(data)['k'] == 'state' }, 'host did not send state packets')
h.close
puts 'PASS deathmatch client: 18s simulation with 120ms host RPC, no FIFO growth, fresh snapshots and no reconnect'
h = DeathmatchClientTest::Harness.new(players: ['Alice', 'bot:20:1'], viewers: ['Alice'], connected: false)
owner = h.clients['Alice']
assert(owner.engine && owner.engine.players.length == 2, 'local game must initialize before Communications connects')
h.advance(2)
h.surfaces['Alice'].controls[:forward] = 1
h.advance(5)
engine = owner.engine
assert(engine.players[0].y > 2, 'human plus bot game cannot move without a network endpoint')
h.channels['Alice'].connected = true
h.channels['Alice'].epoch = 'first-endpoint'
h.advance(2)
assert(owner.engine.equal?(engine) && engine.players[0].y > 2, 'first endpoint must not restart local play')
assert(h.forms['Alice'].timers.length == 1, 'view must own one native timer')
owner.attach_view(h.forms['Alice'], h.surfaces['Alice'])
assert(h.forms['Alice'].timers.length == 1, 'same view duplicated its timer')
h.close
assert(h.forms['Alice'].timers.empty? && h.audios['Alice'].closed, 'close leaked timer or audio')
puts 'PASS deathmatch client: endpoint-free local lifecycle'

h = DeathmatchClientTest::Harness.new(players: %w[Alice Bob Carol])
h.advance(4)
h.surfaces['Bob'].controls[:forward] = 1
h.surfaces['Carol'].controls[:strafe] = -1
h.surfaces['Watcher'].controls[:fire] = true
h.advance(5)
host = h.clients['Alice']
assert(host.engine.players[1].y > 2 && host.engine.players[2].x < 6, 'authenticated guest controls did not reach host simulation')
assert(h.clients['Bob'].engine.nil? && h.clients['Watcher'].engine.nil?, 'guest must not simulate host physics')
assert(h.clients['Bob'].snapshot['p'][1][1] > 2 && !h.clients['Watcher'].paused, 'players and observer did not receive current owner snapshots')
assert(host.engine.players.all? { |p| p.ammo == 12 }, 'observer sent gameplay controls')
h.channels.each do |name, channel|
  assert(channel.dialect == 'deathmatch-2' && channel.routing == :owner, 'wrong Communications dialect or route')
  assert(channel.required_members == (name == 'Alice' ? [] : ['Alice']), 'join/snapshot delivery incorrectly requires every observer')
end
packet = JSON.parse(h.channels['Bob'].sent.last)
body = packet['d'].merge('i' => [0, 0, 0, true])
['Mallory', 'Watcher'].each { |sender| h.inject('Alice', sender, body, kind: 'input', sequence: 999) }
h.inject('Alice', 'Bob', body, kind: 'input', sequence: packet['n'])
h.inject('Alice', 'Bob', body, kind: 'input', sequence: 999, epoch: 'old')
h.inject('Alice', 'Bob', body.merge('player' => 'Alice'), kind: 'input', sequence: 999)
h.advance(1, names: ['Alice'])
assert(host.engine.players[1].ammo == 12, 'spoof, duplicate, stale epoch or payload identity authorized a shot')
valid_snapshot = h.clients['Bob'].snapshot
snapshot_packet = h.channels['Alice'].sent.reverse.map { |data| JSON.parse(data) }.find { |packet| packet.dig('d', 'action') == 'snapshot' }
invalid_body = Marshal.load(Marshal.dump(snapshot_packet['d']))
invalid_body['state']['p'][0][0] = Float::NAN
h.inject('Bob', 'Alice', invalid_body, kind: 'state', sequence: 999)
h.inject('Bob', 'Watcher', snapshot_packet['d'], kind: 'state', sequence: 1000)
h.inject('Bob', 'Alice', snapshot_packet['d'].merge(7 => 'not a JSON object key'), kind: 'state', sequence: 1001)
h.inject('Alice', 'Bob', body.merge(7 => 'not a JSON object key'), kind: 'input', sequence: 1001)
h.advance(1, names: ['Bob', 'Alice'])
assert(h.clients['Bob'].snapshot == valid_snapshot, 'invalid numeric state or nonowner snapshot was exposed')
h.close
puts 'PASS deathmatch client: three-player host authority, observer snapshot, authenticated input and state validation'

h = DeathmatchClientTest::Harness.new(owner: 'Watcher')
h.advance(4)
body = h.channels['Watcher'].sent.reverse.map { |data| JSON.parse(data) }.find { |packet| packet.dig('d', 'action') == 'snapshot' }['d']
body['state']['p'][0][3] = 90
h.inject('Bob', 'Watcher', body, kind: 'state', sequence: 100)
h.advance(1, names: ['Bob'])
assert(h.clients['Bob'].snapshot['p'][0][3] == 90, 'valid observer-owner state was rejected')
body = Marshal.load(Marshal.dump(body))
body['state']['p'][0][3] = 50
[99, 100].each { |n| h.inject('Bob', 'Watcher', body, kind: 'state', sequence: n) }
h.inject('Bob', 'Watcher', body, kind: 'event', sequence: 101)
h.inject('Bob', 'Watcher', body, kind: 'state', sequence: 102, match: 'wrong-match')
h.inject('Bob', 'Watcher', body, kind: 'state', sequence: 103, epoch: 'old-epoch')
h.inject('Bob', 'Watcher', body.merge('g' => 0), kind: 'state', sequence: 104)
h.inject('Bob', 'Watcher', body.merge('r' => 'wrong-roster'), kind: 'state', sequence: 105)
h.inject('Bob', 'Alice', body, kind: 'state', sequence: 106)
h.advance(1, names: ['Bob'])
assert(h.clients['Bob'].snapshot['p'][0][3] == 90, 'stale, reordered, reliable-lane or unauthenticated state replaced observer-owner snapshot')
h.close
puts 'PASS deathmatch client: observer-owner state ordering, lane, match, epoch, generation and roster validation'

h = DeathmatchClientTest::Harness.new
h.advance(3)
h.surfaces['Alice'].controls[:forward] = 1
h.advance(3)
engine = h.clients['Alice'].engine
position = engine.players[0].y
assert(h.surfaces['Carol'].on_deathmatch_command, 'Join button was not bound to client')
h.surfaces['Carol'].on_deathmatch_command.call('join')
h.advance(3)
assert(h.clients['Alice'].context_data['deathmatch_join'] == 'Carol', 'room observer join was not authenticated and queued')
assert(h.clients['Carol'].context_data.values.all?(&:nil?), 'nonowner exposed a durable action')
h.inject('Alice', 'Mallory', {'action' => 'join'}, sequence: 900)
h.inject('Alice', 'Watcher', {'action' => 'join', 'name' => 'Mallory'}, sequence: 900)
h.inject('Alice', 'cArOl', {'action' => 'join'}, sequence: JSON.parse(h.channels['Carol'].event_sent.last)['n'])
h.advance(1)
h.commit_join
assert(h.clients['Alice'].engine.equal?(engine) && engine.players.length == 3 && engine.players[0].y >= position,
  'late join reset existing positions or failed to append a seat')
assert(h.clients['Alice'].context_data['deathmatch_join'].nil?, 'duplicate or spoofed join survived durable acknowledgement')
h.advance(3)
h.surfaces['Carol'].controls[:commands] = ['reload', 'turn_left', 'turn_right']
h.surfaces['Carol'].controls[:strafe] = 1
h.advance(3)
assert(engine.commands.last(3) == [[2, 'reload'], [2, 'turn_left'], [2, 'turn_right']], 'reliable guest commands lost their authenticated seat or order')
command_packet = JSON.parse(h.channels['Carol'].event_sent.last)
h.inject('Alice', 'Carol', command_packet['d'], sequence: command_packet['n'])
h.advance(1, names: ['Alice'])
assert(engine.commands.length == 3, 'duplicate reliable command applied twice')
h.surfaces['Alice'].controls[:fire] = true
8.times { h.advance; break if h.clients['Alice'].context_data['deathmatch_kill'] }
pending = h.clients['Alice'].context_data['deathmatch_kill']
assert(pending == '1:0:1', 'host kill did not reach durable pending context')
assert(h.replay.state[:scores] == [0, 0, 0], 'real-time client wrote durable scores itself')
steps = engine.steps.length
h.advance(5)
assert(engine.steps.length == steps + 5 && !h.clients['Alice'].paused, 'saving a kill froze the arena')
assert(h.clients['Alice'].context_data['deathmatch_kill'] == pending, 'unsaved kill changed while the arena kept running')
h.surfaces['Alice'].controls[:fire] = false
h.channels['Alice'].connected = false
h.advance(2)
h.channels['Alice'].connected = true
h.advance(2)
assert(h.clients['Alice'].context_data['deathmatch_kill'] == pending && h.clients['Alice'].engine.equal?(engine), 'same-session reconnect lost or repeated a pending kill')
h.commit_kill
assert(h.replay.state[:scores] == [1, 0, 0] && h.clients['Alice'].context_data['deathmatch_kill'] == '2:0:1', 'a kill made while the first was saved was lost or reordered')
h.commit_kill
assert(h.replay.state[:scores] == [2, 0, 0] && h.clients['Alice'].context_data['deathmatch_kill'].nil?, 'durable kill acknowledgement did not retire pending event')
h.advance(3)
assert(h.clients['Alice'].engine.equal?(engine) && !h.clients['Alice'].paused, 'kill acknowledgement restarted or stranded arena')
h.close
puts 'PASS deathmatch client: authenticated late join, reliable commands, pending kill and durable acknowledgement'

h = DeathmatchClientTest::Harness.new(owner: 'Watcher')
h.advance(3)
h.surfaces['Watcher'].on_deathmatch_command.call('join')
assert(h.clients['Watcher'].context_data['deathmatch_join'] == 'Watcher', 'observer owner could not join through local validation')
h.commit_join
5.times do |i|
  name = "Visitor#{i}"
  h.add(name)
  h.advance(3)
  h.surfaces[name].on_deathmatch_command.call('join')
  h.advance(3)
  h.commit_join
end
assert(h.replay.players.length == 8, 'late join failed before eight seats')
h.surfaces['Carol'].on_deathmatch_command.call('join')
h.advance(3)
assert(h.clients['Watcher'].context_data['deathmatch_join'].nil? && h.clients['Watcher'].engine.players.length == 8, 'ninth player was admitted')
h.close
puts 'PASS deathmatch client: observer owner and eight-seat admission limit'

h = DeathmatchClientTest::Harness.new
h.advance(4)
h.surfaces['Bob'].controls[:forward] = 1
h.advance(4)
h.surfaces['Bob'].active = false
h.surfaces['Bob'].controls[:commands] = ['reload']
h.advance(3)
y = h.clients['Alice'].engine.players[1].y
h.advance(3)
assert(h.clients['Alice'].engine.players[1].y == y && h.clients['Alice'].engine.commands.empty?, 'focus loss leaked held movement or command')
h.surfaces['Bob'].active = true
h.surfaces['Bob'].controls[:fire] = true
h.advance(2)
assert(h.clients['Alice'].engine.players[1].ammo == 12, 'first resumed frame reused a held attack')
assert(h.channels['Bob'].event_sent.none? { |data| JSON.parse(data).dig('d', 'command') == 'fire' }, 'focus recovery queued a shot')
h.surfaces['Bob'].controls[:forward] = 1
h.advance(3)
assert(h.clients['Alice'].engine.players[1].y > y, 'fresh input never resumed after focus return')
h.clients['Bob'].detach_view
h.advance(12, names: ['Alice'])
y = h.clients['Alice'].engine.players[1].y
h.advance(4, names: ['Alice'])
assert(h.clients['Alice'].engine.players[1].y == y, 'expired guest controls kept ghost movement')
h.clients['Bob'].attach_view(h.forms['Bob'], h.surfaces['Bob'])
h.advance(4)
h.surfaces['Bob'].controls[:fire] = true
module GameRoomUI; class PendingOperation; end; end unless defined?(GameRoomUI::PendingOperation)
ui = Object.new
def ui.update; end
adapter = h.clients['Bob'].network_task_ui(ui: ui, title: 'Write', show_after: 5, cancellation_token: Object.new)
adapter.update
h.advance(3, names: ['Alice'])
assert(h.clients['Alice'].engine.players[1].ammo == 12, 'network progress UI leaked attack input')
assert(h.surfaces['Bob'].clears > 0, 'recovery did not drain surface-held controls')
h.close
puts 'PASS deathmatch client: focus/modal neutralization, fresh resume and remote input TTL'

h = DeathmatchClientTest::Harness.new
h.advance(4)
h.channels['Alice'].drop = true
h.advance(60)
assert(h.clients['Bob'].paused && h.clients['Watcher'].paused, 'stale snapshot left player or observer active')
assert(!h.channels['Bob'].reasons.empty? && !h.channels['Watcher'].reasons.empty?, 'stream timeout did not request Communications recovery')
h.channels['Alice'].drop = false
['Bob', 'Watcher'].each { |name| h.channels[name].connected = true }
h.advance(5)
assert(!h.clients['Bob'].paused && !h.clients['Watcher'].paused, 'same-epoch recovery stranded player or observer')
engine = h.clients['Alice'].engine
h.surfaces['Alice'].controls[:forward] = 1
h.advance(3)
y = engine.players[0].y
h.clients['Alice'].update_table_control({'__control_ready' => false})
h.advance(3)
assert(engine.players[0].y == y && h.clients['Alice'].paused, 'unready control epoch continued host simulation')
control = {'__control_ready' => true, '__control_epoch' => 'replacement', '__table_owner' => 'Watcher', '__controllers' => {}}
old_channels = h.channels.dup
h.replay.players[1] = 'Carol'
h.replay.state[:owner] = 'Watcher'
h.replay.state[:scores] = [2, 1]
h.replay.state[:deaths] = [1, 2]
h.replay.state[:kill_sequence] = 3
h.clients.each_value { |client| client.update_table_control(control) }
h.refresh
h.advance(5)
assert(h.clients['Alice'].engine.nil? && h.clients['Watcher'].engine.players.map(&:kills) == [2, 1], 'owner/controller change did not restore durable score on new authority')
assert(old_channels.values.none?(&:connected?), 'control replacement left old endpoint open')
assert(h.programs.values.all? { |program| GameRoomPing.for(program).communications_channel == h.channels.find { |name, _| h.programs[name].equal?(program) }.last }, 'ping retained old channel after control replacement')
assert(h.clients['Alice'].snapshot['k'] == 3 && !h.clients['Alice'].paused, 'new owner generation did not recover guests')
h.close
puts 'PASS deathmatch client: heartbeat, same-epoch player/observer recovery, control replacement and ping lifecycle'

h = DeathmatchClientTest::Harness.new(players: %w[Alice Bob Carol P4 P5 P6 P7 P8])
engine = h.clients['Alice'].engine
def engine.snapshot
  result = super
  result['p'].each do |row|
    row[0], row[1], row[2] = 31.123456789, 23.123456789, 359.123456789
    row[4] = 50
    row[5], row[6], row[7] = 1.123456789, 2.123456789, 1.123456789
    row[8] = row[9] = GameRoomRealtime::Protocol::MAX_SEQUENCE
  end
  result['fx'] = 12.times.map { |i| [GameRoomRealtime::Protocol::MAX_SEQUENCE - 12 + i, 'shot', i % 8, 31.123456789, 23.123456789, nil] }
  result
end
h.advance(5)
packets = h.channels['Alice'].sent.map { |data| JSON.parse(data) }.select { |packet| packet.dig('d', 'action') == 'snapshot' }
assert(packets.any? && h.channels['Alice'].sent.all? { |data| data.bytesize <= 1100 }, 'eight-player snapshot exceeded protocol cap')
assert(packets.last['d']['state']['p'].length == 8 && packets.last['d']['state']['fx'].length < 12, 'packet budget removed gameplay instead of optional old effects')
assert(h.clients['Bob'].snapshot && h.audios['Bob'].updates.all? { |row| row[0]['fx'].empty? }, 'initial snapshot replayed historical effects')
assert(h.clients['Bob'].snapshot['p'].all? { |row| row[4] == 50 }, 'valid full RTR magazines were rejected or clamped')
snapshot = h.clients['Bob'].snapshot
bad_states = []
[->(s) { s['p'].pop }, ->(s) { s['p'][0][0] = 33 }, ->(s) { s['p'][0][1] = -1 },
 ->(s) { s['p'][0][4] = 251 }, ->(s) { s['p'][0][2] = 360 }, ->(s) { s['p'][0][3] = 2_147_483_648 },
 ->(s) { s['p'][0][5] = Float::INFINITY }, ->(s) { s['fx'] = [[1, 'shot', 8, 2, 2, nil]] }].each do |mutate|
  state = Marshal.load(Marshal.dump(snapshot)); mutate.call(state); bad_states << state
end
bad_states.each_with_index do |state, index|
  h.inject('Bob', 'Alice', packets.last['d'].merge('state' => state), kind: 'state', sequence: 1000 + index)
end
h.advance(1, names: ['Bob'])
assert(h.clients['Bob'].snapshot == snapshot, 'out-of-bounds or roster-mismatched snapshot changed exposed state')
h.channels['Bob'].connected = false
h.advance(1, names: ['Bob'])
h.channels['Bob'].connected = true
h.advance(5)
assert(!h.clients['Bob'].paused && h.audios['Bob'].updates.all? { |row| row[0]['fx'].empty? }, 'same-epoch reconnect replayed old audio')
h.clients['Alice'].instance_variable_set(:@sequence, GameRoomRealtime::Protocol::MAX_SEQUENCE)
h.advance(2, names: ['Alice'])
assert(h.channels['Alice'].reasons.include?('DeathmatchSequenceExhausted'), 'event counter exceeded safe protocol bound')
h.close
puts 'PASS deathmatch client: eight-seat packet budget, strict numeric/roster bounds and reconnect audio baseline'

h = DeathmatchClientTest::Harness.new(native: true)
h.advance(100)
assert(h.channels.values.all?(&:connected?) && h.clients.values.none?(&:paused), 'real EventChannel failed finite four-client setup')
h.surfaces['Carol'].on_deathmatch_command.call('join')
h.advance(10)
assert(h.clients['Alice'].context_data['deathmatch_join'] == 'Carol', 'real reliable lane did not deliver late admission')
h.commit_join
h.advance(10)
h.surfaces['Bob'].controls[:forward] = 1
h.surfaces['Carol'].controls[:strafe] = 1
h.advance(10)
assert(h.clients['Alice'].engine.players[1].y > 2 && h.clients['Alice'].engine.players[2].x > 6, 'real unreliable lane lost three-client controls')
epoch = h.channels['Bob'].epoch
h.native_bus.sessions['Bob'].fail_next = true
h.surfaces['Bob'].controls[:commands] = ['reload']
h.advance(90)
assert(h.channels['Bob'].epoch == epoch && !h.clients['Bob'].paused, 'failed reliable RPC could not recover in same native session')
h.surfaces['Bob'].controls[:commands] = ['turn_left']
h.advance(8)
assert(h.clients['Alice'].engine.commands.last == [1, 'turn_left'], 'same-epoch rejoin reset event numbers or stranded reliable commands')
engine = h.clients['Alice'].engine
h.surfaces['Alice'].controls[:fire] = true
8.times { h.advance; break if h.clients['Alice'].context_data['deathmatch_kill'] }
pending = h.clients['Alice'].context_data['deathmatch_kill']
assert(pending == '1:0:1', 'real-channel scenario did not produce a pending kill')
h.surfaces['Alice'].controls[:fire] = false
failed_session = h.native_bus.sessions['Carol']
failed_session.fail_next = true
# A discrete guest command fails while the host is awaiting durable acknowledgement.
h.clients['Carol'].send(:emit_event, {'action' => 'command', 'g' => h.clients['Carol'].instance_variable_get(:@generation),
  'r' => h.clients['Carol'].instance_variable_get(:@roster), 'command' => 'reload'})
h.advance(90)
assert(failed_session.fail_next == false, 'pending-kill scenario never exercised the failed reliable RPC')
assert(h.clients['Alice'].engine.equal?(engine) && h.clients['Alice'].context_data['deathmatch_kill'] == pending, 'guest reliable failure discarded unconfirmed kill')
h.commit_kill
h.advance(10)
assert(h.clients.values.none?(&:paused) && h.clients['Watcher'].snapshot['k'] == 1, 'durable kill acknowledgement did not converge through real channels')
h.close
assert(h.native_bus.endpoints.values.all?(&:closed?), 'real EventChannel endpoint leaked on close')
puts 'PASS deathmatch client: real EventChannel four-client join/control/kill, failed RPC and same-epoch reconnect'

require_relative '../../../lib/deathmatch/engine'
h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
h.advance(100)
engine = h.clients['Alice'].engine
channel = h.channels['Bob']
deliver = channel.method(:send_event)
delayed = []
channel.define_singleton_method(:send_event) { |data| delayed << data; true }
h.clients['Bob'].instance_variable_set(:@next_send, h.now)
h.surfaces['Bob'].controls[:fire] = true
h.advance(1, seconds: 0.01)
h.surfaces['Bob'].controls[:fire] = false
h.advance(60, seconds: 0.01)
assert(engine.players[1].ammo == 50, 'movement packets fired before ordered command delivery')
delayed.each { |data| deliver.call(data) }
h.advance(3)
assert(engine.players[1].ammo == 49, 'same tap fired again when reliable press arrived after 600ms')
h.close
puts 'PASS deathmatch client: movement cannot fire; a shot delayed 600ms executes once'

h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
h.advance(100)
engine = h.clients['Alice'].engine
channel = h.channels['Bob']
deliver = channel.method(:send)
delayed = []
channel.define_singleton_method(:send) { |data| delayed << data; true }
h.clients['Bob'].instance_variable_set(:@next_send, h.now)
h.surfaces['Bob'].controls[:fire] = true
h.advance(1, seconds: 0.01)
h.surfaces['Bob'].controls[:fire] = false
h.advance(60, seconds: 0.01)
assert(engine.players[1].ammo == 49, 'reliable press was lost while input packets were delayed')
deliver.call(delayed.shift)
h.advance(3, seconds: 0.01)
assert(engine.players[1].ammo == 49, 'same tap fired again when first held input arrived after 600ms')
delayed.each { |data| deliver.call(data) }
channel.define_singleton_method(:send) { |data| deliver.call(data) }
h.advance(3)
h.surfaces['Bob'].controls[:fire] = true
h.advance(1, seconds: 0.01)
h.surfaces['Bob'].controls[:fire] = false
h.advance(4)
assert(engine.players[1].ammo == 48, 'new press after release was suppressed by the previous press identity')
h.close
puts 'PASS deathmatch client: reliable-first tap deduplicates held input delayed 600ms; next press fires'

h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob Watcher],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
h.advance(100)
engine = h.clients['Alice'].engine
input_body = JSON.parse(h.channels['Bob'].sent.last)['d']
fire_body = {'action' => 'command', 'command' => 'fire', 'g' => input_body['g'], 'r' => input_body['r'],
  'aim' => [0, 0.0], 'life' => 0}
max_sequence = GameRoomRealtime::Protocol::MAX_SEQUENCE
[nil, '1', 1.0, -1, max_sequence + 1].each do |invalid|
  h.inject('Alice', 'Bob', input_body, kind: 'input', sequence: invalid)
  h.inject('Alice', 'Bob', fire_body, sequence: invalid)
end
[fire_body.reject { |key, _| key == 'command' }, fire_body.merge('extra' => 1),
 fire_body.merge('g' => 0), fire_body.merge('r' => 'stale')].each do |invalid|
  h.inject('Alice', 'Bob', invalid, sequence: 10_000)
end
%w[Mallory Watcher].each do |sender|
  h.inject('Alice', sender, fire_body, sequence: 10_000)
  h.inject('Alice', sender, input_body, kind: 'input', sequence: 10_000)
end
h.advance(1, names: ['Alice'])
assert(engine.players[1].ammo == 50, 'malformed or unauthorized fire press consumed ammunition')
h.inject('Alice', 'Bob', input_body.merge('i' => [0, 0, 0]), kind: 'input', sequence: 1000)
h.advance(60, seconds: 0.01, names: ['Alice'])
h.inject('Alice', 'Bob', fire_body, sequence: 1)
h.advance(1, names: ['Alice'])
assert(engine.players[1].ammo == 49, 'neutral counter retired a reliable tap or invalid counter poisoned sequence tracking')
h.advance(20, names: ['Alice'])
h.inject('Alice', 'Bob', fire_body, sequence: 2)
h.advance(1, names: ['Alice'])
assert(engine.players[1].ammo == 48, 'later independent reliable press was suppressed')
h.advance(20, names: ['Alice'])
2.times do |index|
  h.inject('Alice', 'Bob', input_body.merge('i' => [0, 0, 0, true]), kind: 'input', sequence: 1001 + index)
  h.advance(1, names: ['Alice'])
end
assert(engine.players[1].ammo == 48, 'older input press restarted continuous fire after a newer reliable press')
h.close
puts 'PASS deathmatch client: strict press validation, neutral input does not consume taps, stale press isolation'

h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
h.advance(100)
engine = h.clients['Alice'].engine
bob = h.clients['Bob']
press = lambda do
  bob.instance_variable_set(:@next_send, h.now + 0.04)
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(1, seconds: 0.01)
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(60, seconds: 0.01)
end
press.call
packet = h.channels['Bob'].event_sent.map { |data| JSON.parse(data) }.select { |value| value.dig('d', 'command') == 'fire' }.last
assert(packet['n'] == 1 && engine.players[1].ammo == 49, 'first tap lacks its reliable event identity')
h.channels['Bob'].connected = false
h.advance(1)
h.channels['Bob'].connected = true
h.advance(5)
press.call
assert(h.channels['Bob'].event_sent.map { |data| JSON.parse(data) }.select { |value| value.dig('d', 'command') == 'fire' }.last['n'] == 3 && engine.players[1].ammo == 48,
  'same-epoch reconnect reset the press counter or suppressed fresh fire')
h.inject('Alice', 'bOb', packet['d'], sequence: packet['n'])
h.advance(1, names: ['Alice'])
assert(engine.players[1].ammo == 48, 'same-epoch reconnect forgot a processed press')
h.channels.each_value { |channel| channel.epoch = 'epoch2' }
h.advance(5)
press.call
assert(h.channels['Bob'].event_sent.map { |data| JSON.parse(data) }.select { |value| value.dig('d', 'command') == 'fire' }.last['n'] == 1 && engine.players[1].ammo == 47,
  'new epoch did not reset sender and receiver press counters together')
h.inject('Alice', 'Bob', packet['d'], sequence: 1000, epoch: 'epoch1')
h.advance(1, names: ['Alice'])
assert(engine.players[1].ammo == 47, 'old-epoch fire crossed into a new press namespace')
h.replay.players.reverse!
h.refresh
h.advance(5)
engine = h.clients['Alice'].engine
press.call
current = JSON.parse(h.channels['Bob'].event_sent.last)
assert(current['n'] > 0 && current['d']['g'] > packet['d']['g'] && engine.players[0].ammo == 49,
  'replacement generation did not reset the press counter for the authenticated new seat')
h.inject('Alice', 'Bob', packet['d'].merge('r' => current['d']['r']), sequence: 1000)
h.advance(1, names: ['Alice'])
assert(engine.players[0].ammo == 49, 'old-generation fire survived a roster replacement')
h.surfaces['Bob'].controls[:commands] = ['reload']
press.call
assert(engine.players[0].ammo == 49 && engine.players[0].reload_left > 0,
  'fire press overtook a same-frame reload command')
bob.instance_variable_set(:@event_sequence, GameRoomRealtime::Protocol::MAX_SEQUENCE)
h.surfaces['Bob'].controls[:fire] = true
h.advance(1)
assert(h.channels['Bob'].reasons.include?('DeathmatchSequenceExhausted'), 'fire counter escaped the finite protocol bound')
assert(h.channels.values.all? { |channel| (channel.sent + channel.event_sent).all? { |data| data.bytesize <= 1100 } },
  'fire identity exceeded the protocol packet budget')
h.close
puts 'PASS deathmatch client: press counters survive reconnect, reset on epoch/generation, reject stale fire and respect reload'

h = DeathmatchClientTest::Harness.new(native: true, viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
h.advance(100)
engine = h.clients['Alice'].engine
h.clients['Bob'].instance_variable_set(:@next_send, h.now + 0.04)
h.surfaces['Bob'].controls[:fire] = true
h.advance(1, seconds: 0.01)
h.surfaces['Bob'].controls[:fire] = false
h.advance(10, seconds: 0.01)
assert(engine.players[1].ammo == 49, 'guest quick fire tap between state packets was lost or fired twice')
h.advance(30, seconds: 0.01)
h.surfaces['Bob'].controls[:fire] = true
h.advance(15, seconds: 0.01)
assert(engine.players[1].ammo == 48, 'reliable fire plus held state bypassed the 160ms firing cooldown')
h.advance(5, seconds: 0.01)
assert(engine.players[1].ammo == 47, 'held fire failed to repeat after cooldown and delivery')
h.advance(40, seconds: 0.01)
assert(engine.players[1].ammo == 45, 'held fire did not sustain four shots in 600ms')
h.close
puts 'PASS deathmatch client: reliable short fire tap between state packets and held-fire cooldown'

require_relative '../../../lib/deathmatch/bot'
require_relative '../../../games/deathmatch'
require_relative '../../../lib/game_repository'
require_relative '../../support/deathmatch_rules'
h = DeathmatchClientTest::Harness.new(native: true,
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) },
  bot_factory: ->(seat) { GameRoomDeathmatch::Bot.new(seat) })
h.advance(100)
engine = h.clients['Alice'].engine
engine.players[0].angle = 359.999
engine.players[0].health = 99
h.advance(5)
assert(h.clients['Bob'].snapshot['p'][0][2] == 0 && h.clients['Bob'].snapshot['p'][0][3] == 99, 'wire rounding made valid north-facing orientation an invalid 360-degree snapshot')
engine.players[0].angle = 0
engine.players[1].x, engine.players[1].y = 2, 8
h.surfaces['Alice'].controls[:fire] = true
60.times { h.advance; break if h.clients['Alice'].context_data['deathmatch_kill'] }
assert(h.clients['Alice'].context_data['deathmatch_kill'] == '1:0:1' && engine.players[1].health == 0, 'real Engine hits did not produce a kill through Client controls')
assert(engine.players[0].ammo == 35, 'full-health client kill did not consume exactly fifteen rounds')
assert(h.audios['Alice'].updates.last[2] == false && h.audios['Alice'].updates.last[0]['fx'].any? { |fx| fx[1] == 'death' }, 'durable-score pause suppressed the lethal shot and death audio')
game = GameRoomGames::Deathmatch.new
repository = GameRepository.new(nil, transport: DeathmatchRulesTest::Transport.new)
session = DeathmatchRulesTest.session
replay = game.replay(session, [], repository)
context = GameRoomGames::ActionContext.new(table_owner: 'Alice', local_data: h.clients['Alice'].context_data)
actor = game.automatic_actor(replay, 'Alice', table_owner: 'Alice')
selection = game.automatic_action(replay, actor, context: context)
status, plan = game.action_for(selection, replay, actor, context: context)
assert(status == :ok, 'real Rules adapter rejected host pending kill')
Session.name = 'Alice'
events = repository.append_events(session: session, sequence: 0, events: plan.events, actor: actor, controller: false)
replay = game.replay(session, events, repository)
h.clients.each { |name, client| client.before_wait(replay, name) }
h.advance(10)
assert(h.clients['Alice'].engine.equal?(engine) && h.clients['Alice'].context_data['deathmatch_kill'].nil? && replay.state[:scores] == [1, 0], 'real repository/replay acknowledgement restarted or duplicated kill')
assert(h.clients['Bob'].snapshot['k'] == 1, 'real score acknowledgement did not reach guest snapshot')
h.close
puts 'PASS deathmatch client: real Engine combat -> Client pending -> Rules -> GameRepository -> replay acknowledgement'

h = DeathmatchClientTest::Harness.new
h.advance(4)
h.surfaces['Alice'].controls[:forward] = 1
h.advance(5)
old_engine = h.clients['Alice'].engine
h.replay.players[1] = 'Carol'
h.refresh
h.advance(4)
assert(!h.clients['Alice'].engine.equal?(old_engine) && h.clients['Alice'].engine.players[0].y == 2, 'replaced roster kept old controller physics')
assert(!h.clients['Carol'].paused && h.clients['Carol'].snapshot['p'].length == 2, 'fresh generation did not recover replaced roster')
h.surfaces['Watcher'].on_deathmatch_command.call('join')
h.advance(3)
assert(h.clients['Alice'].context_data['deathmatch_join'] == 'Watcher', 'valid admission was not pending before departure')
h.members.delete('Watcher')
assert(h.clients['Alice'].context_data['deathmatch_join'].nil?, 'departed room member retained admission authority')
h.clients['Alice'].update_table_control({'__control_ready' => false})
h.surfaces['Carol'].controls[:commands] = ['turn_right']
h.advance(3)
assert(h.clients['Alice'].engine.commands.empty?, 'remote command mutated unready table control')
h.close
puts 'PASS deathmatch client: roster replacement, departed admission and unready control isolation'

h = DeathmatchClientTest::Harness.new(players: ['Alice', 'bot:20:1'], viewers: ['Alice'], connected: false,
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) },
  bot_factory: ->(seat) { GameRoomDeathmatch::Bot.new(seat) })
1500.times { h.advance; break if h.clients['Alice'].context_data['deathmatch_kill'] }
assert(h.clients['Alice'].context_data['deathmatch_kill'] == '1:1:0', 'real bot did not score through endpoint-free Client in finite simulation')
h.commit_kill
h.advance(210)
assert(h.clients['Alice'].engine.players[0].health > 0, 'real Client durable acknowledgement did not resume respawn countdown')
h.close
puts 'PASS deathmatch client: real bot endpoint-free combat and post-ack respawn'

if native_controls
  module GameSurfaces; module ActionEmitter; end; end unless defined?(GameSurfaces::ActionEmitter)
  require_relative '../../../lib/game_surfaces/deathmatch_surface'
  h = DeathmatchClientTest::Harness.new(players: ['Alice', 'bot:20:1'], viewers: ['Alice'], connected: false)
  driver = DeathmatchClientTest::KeyboardDriver.new(h)
  $native_tutorial_driver = driver
  EltenAPI::KeyboardState.reset
  spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: ['Alice', 'Computer'],
    viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  chat = EditBox.new('Chat', text: 'Draft', quiet: true)
  form = GameRoomUI::Form.new(surface.fields + [chat], quiet: true)
  form.focus
  h.clients['Alice'].attach_view(form, surface)
  3.times { driver.frame(form) }
  driver.frame(form, [[0x57, true, driver.state([0x57])]], held: [0x57])
  3.times { driver.frame(form, [], held: [0x57]) }
  engine = h.clients['Alice'].engine
  assert(engine.players[0].y > 2, 'native Timer -> Surface -> Client did not apply W')
  driver.frame(form, [[0x09, true], [0x09, false]], held: [0x57])
  y = engine.players[0].y
  3.times { driver.frame(form, [], held: [0x57]) }
  assert(engine.players[0].y == y && form.fields[form.index].equal?(chat), 'native focus change did not neutralize Client')
  driver.frame(form, [[0x10, true], [0x09, true]], held: [0x10, 0x09, 0x57])
  3.times { driver.frame(form, [], held: [0x57]) }
  assert(engine.players[0].y == y, 'native chat-held movement leaked on return')
  driver.frame(form, [[0x57, false]])
  driver.frame(form, [[0x57, true, driver.state([0x57])]], held: [0x57])
  3.times { driver.frame(form, [], held: [0x57]) }
  assert(engine.players[0].y > y, 'native fresh press remained blocked after focus recovery')
  assert(chat.text == 'Draft', 'Client corrupted native chat draft')
  h.close
  puts 'PASS deathmatch client: native FormTimer + Form/Button + KeyboardState foreground isolation'
  h = DeathmatchClientTest::Harness.new(native: true, viewers: %w[Alice Bob],
    engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
  h.advance(100)
  driver = DeathmatchClientTest::KeyboardDriver.new(h)
  $native_tutorial_driver = driver
  EltenAPI::KeyboardState.reset
  spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
    viewer: 1, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  form = GameRoomUI::Form.new(surface.fields, quiet: true)
  form.focus
  h.clients['Bob'].attach_view(form, surface)
  step = ->(events = []) do
    driver.frame(form, events)
    h.native_bus.finish
    h.clients['Alice'].frame
  end
  4.times { step.call }
  h.clients['Bob'].instance_variable_set(:@next_send, h.now + 0.04)
  step.call([[0x4B, true, driver.state([0x4B])], [0x4B, false]])
  5.times { step.call }
  assert(h.clients['Alice'].engine.players[1].ammo == 49, 'native guest K tap was lost between send ticks')
  20.times { step.call }
  [0x10, 0x12].each do |modifier|
    step.call([[modifier, true, driver.state([modifier])], [0x4B, true, driver.state([modifier, 0x4B])],
      [0x4B, false], [modifier, false]])
    5.times { step.call }
  end
  assert(h.clients['Alice'].engine.players[1].ammo == 49, 'native modified K fired a reliable shot')
  assert(h.clients['Bob'].instance_variable_get(:@event_sequence) == 2, 'native modified K queued a command beyond fire and release')
  h.close
  puts 'PASS deathmatch client: native short K -> reliable RPC -> real Engine, modified K stays neutral'
end
