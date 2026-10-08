require_relative '../../support/deathmatch_client'

h = DeathmatchClientTest::Harness.new(native: true, viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(100, seconds: 0.02)
  host, guest = h.clients.values_at('Alice', 'Bob')
  host.engine.instance_variable_get(:@inventories)[1].pickup(3)
  host.engine.command(1, 'weapon_select_3')
  h.advance(10, seconds: 0.02)
  assert(guest.snapshot['p'][1][12] == 3, 'MG-4 fixture did not select the automatic weapon')
  worker = h.channels['Bob'].instance_variable_get(:@event_work).instance_variable_get(:@work)
  worker.define_singleton_method(:finish) do
    unless @delayed_operation.equal?(@operation)
      @delayed_operation, @finish_at = @operation, h.now + 0.12
    end
    super() if h.now >= @finish_at
  end
  h.surfaces['Bob'].controls[:fire] = true
  peak = 0
  250.times do
    h.advance(seconds: 0.02)
    peak = [peak, h.channels['Bob'].instance_variable_get(:@event_outbox).length].max
  end
  assert(peak <= 1, "Holding the trigger filled the reliable queue: #{peak} entries")
  assert(host.engine.players[1].ammo == 0, 'Automatic fire stopped before the magazine was empty')
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(25, seconds: 0.02)
  assert(h.channels['Bob'].instance_variable_get(:@event_outbox).empty?, 'Release is still waiting behind shots')
  ammo = host.engine.players[1].ammo
  h.advance(150, seconds: 0.02)
  assert(host.engine.players[1].ammo == ammo, 'Released trigger kept firing')
  commands = h.native_bus.sessions['Bob'].instance_variable_get(:@reliable_sent).map { |data, _| JSON.parse(data).dig('d', 'command') }
  assert(commands.count('fire') == 1 && commands.count('fire_release') == 1, 'Trigger hold did not reduce reliable traffic to two edges')
  puts "PASS guest automatic fire: 120 ms reliable transport, peak queue #{peak}, prompt release"
ensure
  h.close
end

# A lost/delayed reliable release must not extend a burst while fresh input
# already says that the key is up. Reordered old input cannot revive it.
h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(100)
  host = h.clients['Alice']
  channel = h.channels['Bob']
  deliver = channel.method(:send_event)
  channel.define_singleton_method(:send_event) do |data|
    JSON.parse(data).dig('d', 'command') == 'fire_release' || deliver.call(data)
  end
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(30, seconds: 0.02)
  held = JSON.parse(channel.sent.last)
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(10, seconds: 0.02)
  ammo = host.engine.players[1].ammo
  h.advance(40, seconds: 0.02)
  assert(host.engine.players[1].ammo == ammo, 'Lost reliable release caused stuck fire despite neutral input')
  h.inject('Alice', 'Bob', held['d'], kind: 'input', sequence: held['n'])
  h.advance(10, seconds: 0.02)
  assert(host.engine.players[1].ammo == ammo, 'Old held input revived a released trigger')
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(10, seconds: 0.02)
  assert(host.engine.players[1].ammo < ammo, 'A fresh trigger press after a lost release was ignored')
  h.channels['Bob'].drop = true
  h.advance(30, seconds: 0.02)
  ammo = host.engine.players[1].ammo
  h.advance(30, seconds: 0.02)
  assert(host.engine.players[1].ammo == ammo, 'Missing input kept an automatic trigger alive')
  puts 'PASS release over input, stale input rejection, fresh repress and input timeout'
ensure
  h.close
end

# Hold semantics must not turn a semi-automatic weapon into an automatic one.
h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  h.advance(100)
  engine = h.clients['Alice'].engine
  engine.instance_variable_get(:@inventories)[1].pickup(5)
  engine.command(1, 'weapon_select_5')
  h.advance(10)
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(100, seconds: 0.02)
  assert(engine.players[1].ammo == 49, 'Holding a semi-automatic weapon fired more than once')
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(10)
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(20)
  assert(engine.players[1].ammo == 48, 'A released semi-automatic weapon did not rearm')
  h.surfaces['Bob'].active = false
  h.advance(10)
  assert(h.clients['Alice'].instance_variable_get(:@held_attacks).empty?, 'Leaving the field retained the trigger')
  puts 'PASS semi-automatic hold, rearming and focus release'
ensure
  h.close
end
