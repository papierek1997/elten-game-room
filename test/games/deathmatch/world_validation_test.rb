require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'

captured = []
h = DeathmatchClientTest::Harness.new(viewers: [], engine_factory: ->(**args) { captured << args; GameRoomDeathmatch::Engine.new(**args) })
h.add('Alice')
h.add('Bob')
h.advance(5)
host, guest = h.clients.values_at('Alice', 'Bob')
state = Marshal.load(Marshal.dump(host.snapshot))
state['p'][0][3] = 125
raise 'new health above one hundred rejected' unless guest.send(:valid_snapshot?, state)
state['p'][0][4] = 51
raise 'MK-14 snapshot exceeded its own magazine capacity' if guest.send(:valid_snapshot?, state)
state['p'][0][12], state['p'][0][13], state['p'][0][14] = 10, 1, 1 << 10
state['p'][0][4] = 150
raise 'M16 reload capacity rejected' unless guest.send(:valid_snapshot?, state)
state['p'][0][4] = 151
raise 'M16 snapshot exceeded its own magazine capacity' if guest.send(:valid_snapshot?, state)
expected_seed = host.instance_variable_get(:@match).to_i(16)
raise 'new matches repeat a fixed loot seed' unless captured.first[:seed] == expected_seed && expected_seed != 0
h.close
puts 'PASS per-weapon magazine validation, health rewards and session-specific loot seed'

h = DeathmatchClientTest::Harness.new(viewers: %w[Alice Bob], engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
h.advance(5)
host, guest = h.clients.values_at('Alice', 'Bob')
alice, bob = host.engine.players
alice.x, alice.y, alice.shield_left = 4.0, 7.0, 0.0
bob.x, bob.y, bob.angle, bob.shield_left = 4.0, 4.0, 0.0, 0.0
host.engine.command(1, 'weapon_next')
raise 'stale-snapshot fixture is not on original rifle' unless guest.snapshot['p'][1][12] == 0 && host.engine.weapon(1).id == 4
h.channels['Alice'].drop = true
h.surfaces['Bob'].controls[:fire] = true
h.advance(1, names: ['Bob'])
h.advance(1, names: ['Alice'])
h.surfaces['Bob'].controls[:fire] = false
h.advance(1, names: ['Bob'])
h.advance(10, names: ['Alice'])
raise 'short tap became an uncancelled melee strike because the guest still saw a rifle' unless alice.health == 100
h.close
puts 'PASS trigger release cancels authoritative melee even when the guest weapon snapshot is stale'
