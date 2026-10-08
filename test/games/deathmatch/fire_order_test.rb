require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'

failures = []
checks = 0
run_case = lambda do |name, &test|
  begin
    test.call
    checks += 1
    puts "PASS #{name}"
  rescue StandardError => error
    failures << "#{name}: #{error.message}"
    warn "FAIL #{failures.last}"
  end
end
factory = ->(**args) { GameRoomDeathmatch::Engine.new(**args) }

run_case.call('two delayed movement samples cannot repeat an 80ms fire tap') do
  h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob], engine_factory: factory)
  h.advance(100)
  engine = h.clients['Alice'].engine
  channel = h.channels['Bob']
  deliver = channel.method(:send)
  delayed = []
  channel.define_singleton_method(:send) { |data| delayed << data; true }
  h.clients['Bob'].instance_variable_set(:@next_send, h.now)
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(8, seconds: 0.01)
  held_samples = delayed.dup
  assert(held_samples.length >= 2, 'reproduction did not include two held samples')
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(60, seconds: 0.01)
  assert(engine.players[1].ammo == 49, 'reliable tap did not fire once')
  held_samples.each do |data|
    deliver.call(data)
    h.advance(5, seconds: 0.01)
  end
  assert(engine.players[1].ammo == 49, "delayed held samples repeated the shot: ammo #{engine.players[1].ammo}")
  deliver.call(delayed.last)
  h.advance(20, seconds: 0.01)
  assert(engine.players[1].ammo == 49, 'release repeated the shot')
ensure
  h&.close
end

run_case.call('same-frame reload precedes fire even when movement packet is immediately due') do
  h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob], engine_factory: factory)
  h.advance(100)
  engine = h.clients['Alice'].engine
  engine.players[1].ammo = 49
  h.clients['Bob'].instance_variable_set(:@next_send, h.now)
  h.surfaces['Bob'].controls[:commands] = ['reload']
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(1, seconds: 0.01)
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(1, seconds: 0.01)
  commands = h.channels['Bob'].event_sent.map { |data| JSON.parse(data).dig('d', 'command') }.compact
  assert(commands.last(3) == ['reload', 'fire', 'fire_release'], 'outgoing discrete command order changed')
  assert(engine.players[1].reload_left > 0 && engine.players[1].ammo == 49,
    "fire overtook reload: ammo #{engine.players[1].ammo}, reload #{engine.players[1].reload_left}")
ensure
  h&.close
end

run_case.call('late reliable fire executes once and movement never carries a shot') do
  h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob], engine_factory: factory)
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
  assert(engine.players[1].ammo == 50, 'an unreliable movement packet fired before the ordered shot')
  delayed.each { |data| deliver.call(data) }
  h.advance(3, seconds: 0.04)
  assert(engine.players[1].ammo == 49, 'delayed shot was lost or duplicated')
  delayed.each { |data| deliver.call(data) }
  h.advance(12, seconds: 0.04)
  assert(engine.players[1].ammo == 49, 'duplicate reliable packet fired twice')
ensure
  h&.close
end

run_case.call('held fire uses one reliable press and the engine cadence until release') do
  h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob], engine_factory: factory)
  h.advance(100)
  channel = h.channels['Bob']
  delivery = channel.method(:send_event)
  channel.define_singleton_method(:send_event) do |data|
    delivery.call(data)
  end
  before = channel.event_sent.length
  h.surfaces['Bob'].controls[:fire] = true
  h.advance(50, seconds: 0.02)
  requests = h.channels['Bob'].event_sent.drop(before).map { |data| JSON.parse(data).dig('d', 'command') }
  assert(requests.count('fire') == 1, 'held fire created individual reliable shot requests')
  ammo = h.clients['Alice'].engine.players[1].ammo
  assert((50 - ammo).between?(6, 7), 'held fire changed the engine 160ms rifle cadence')
  h.surfaces['Bob'].controls[:fire] = false
  h.advance(2)
  after = h.channels['Bob'].event_sent.length
  h.advance(50, seconds: 0.02)
  assert(h.channels['Bob'].event_sent.length == after, 'release kept generating shots')
  assert(h.clients['Alice'].engine.players[1].ammo == ammo, 'release did not stop the held trigger')
ensure
  h&.close
end

puts "Deathmatch ordered fire: #{checks} passed, #{failures.length} failed"
raise failures.join("\n") unless failures.empty?
