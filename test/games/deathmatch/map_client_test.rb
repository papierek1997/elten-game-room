require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'
require_relative '../../../lib/deathmatch/maps'

def assert(value, message)
  raise message unless value
end

h = DeathmatchClientTest::Harness.new(viewers: [], native: true,
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
h.replay.state[:options]['map'] = 'rtr_arena'
h.add('Alice')
h.add('Bob')
h.advance(30)
host, guest = h.clients.values_at('Alice', 'Bob')
assert(host.engine.map&.id == 'rtr_arena', 'host started the legacy arena instead of the selected RTR map')
assert(guest.snapshot && guest.snapshot['p'].map { |row| row.first(5) } == host.snapshot['p'].map { |row| row.first(5) }, 'selected-map snapshots were rejected by the guest')
assert(guest.snapshot['p'].any? { |row| row[0] > 32 }, 'test never exercised coordinates beyond the legacy bounds')
assert(guest.snapshot['p'].all? { |row| row[4] == 50 }, 'guest rejected or reduced the fifty-round magazine')
h.surfaces['Bob'].controls[:fire] = true
ammo = host.engine.players[1].ammo
h.advance(25)
h.surfaces['Bob'].controls[:fire] = false
h.advance(2)
assert((ammo - host.engine.players[1].ammo).between?(6, 7), 'guest hold does not use the engine rifle cadence')
fire_commands = h.native_bus.sessions['Bob'].instance_variable_get(:@reliable_sent).map { |data, _| JSON.parse(data).dig('d', 'command') }
assert(fire_commands.count('fire') == 1, 'guest still sends an individual event for every shot')
state = Marshal.load(Marshal.dump(host.snapshot))
state['p'][0][0], state['p'][0][1] = -0.1, 0.0
state['fx'] = [[100, 'boundary', 0, -0.1, 0.0, nil]]
assert(guest.send(:valid_snapshot?, state), 'integer-centered edge or its audio was rejected')
state['p'][0][0] = 300
assert(!guest.send(:valid_snapshot?, state), 'snapshot escaped the selected map bounds')
state['p'][0][0] = 0
state['p'][0][4] = 251
assert(!guest.send(:valid_snapshot?, state), 'snapshot accepted an oversized magazine')
h.close
puts 'PASS selected RTR map across native EventChannel, wide/negative bounds, boundary audio and fifty-round validation'
