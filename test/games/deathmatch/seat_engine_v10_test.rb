require_relative '../../../lib/deathmatch/engine'
require_relative '../../../lib/deathmatch/maps'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
cells = Array.new(40, '1')
cells[3 * 5 + 2] = '-1'
map = GameRoomDeathmatch::Maps::Map.new(id: 'seat_door_test', name: 'Seat door test', width: 8, height: 5,
  tile_runs: cells.chunk(&:itself).map { |tile, run| [tile, run.length] }, ambient: [], entities: [], doors: [], warnings: [])
engine = GameRoomDeathmatch::Engine.new(player_count: 3, map: map)
engine.players[0].x, engine.players[0].y, engine.players[0].angle = 3, 1, 0
engine.step(0.1, inputs: {0 => {forward: 1}})
assert(engine.doors.open?(0), 'Fixture never opened the door')
engine.players[0].ammo = 9
engine.command(0, 'reload')
engine.players[1].health = 42
engine.players[1].ammo = 17
other = Marshal.dump(engine.players[1..].map(&:to_a))
world = Marshal.dump([engine.doors.state, engine.presents.state])
state = {active: [false, true, true], seat_resets: {}, scores: [0, 0, 0], deaths: [0, 0, 0]}
engine.configure_seats(state)
assert(Marshal.dump(engine.players[1..].map(&:to_a)) == other, 'Removal changed another character')
assert(Marshal.dump([engine.doors.state, engine.presents.state]) == world, 'Removal reset the world')
10.times { engine.step(0.2, inputs: {0 => {forward: 1, fire: true}}) }
assert(engine.players[0].health == 0 && engine.players[0].ammo == 9, 'Inactive seat moved, reloaded, fired or respawned')
assert(!engine.command(0, 'fire') && !engine.aim(0, 20), 'Inactive seat accepted a command/aim')
engine.configure_seats(state)
assert(!engine.doors.open?(0), 'Inactive seat prevented world timers from advancing')
assert(engine.snapshot['fx'].any? { |effect| effect[1] == 'door_close' }, 'Removing seat zero suppressed automatic world audio')
assert(engine.snapshot['fx'].none? { |effect| effect[2] == 0 && GameRoomDeathmatch::Engine.character_effect?(effect) }, 'Inactive character still has audible effects')
state[:active][0] = true
state[:seat_resets][0] = '10:0'
world = Marshal.dump([engine.doors.state, engine.presents.state])
other = Marshal.dump(engine.players[1..].map(&:to_a))
engine.configure_seats(state)
assert(engine.players[0].health == 100 && engine.players[0].ammo == 50 && engine.weapon(0).id == 0, 'Reset did not spawn a fresh character/loadout')
assert(engine.players[0].reload_left == 0 && engine.players[0].deaths == 0 && engine.players[0].kills == 0, 'Reset retained gameplay debt/score')
assert(Marshal.dump(engine.players[1..].map(&:to_a)) == other && Marshal.dump([engine.doors.state, engine.presents.state]) == world, 'Reuse reset another character or the world')
engine.players[0].health = 71
engine.configure_seats(state)
assert(engine.players[0].health == 71, 'Repeated projection reset the new occupant again')
puts 'PASS stable engine indices, inactive input/respawn/reload/audio exclusion, continuing door timers/world audio, fresh individual loadout and idempotent reset'
