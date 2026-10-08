require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch/custom_maps'
require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/bot'
require_relative '../../../lib/deathmatch/echo_geometry'

codec = GameRoomDeathmatch::CustomMaps
entry = codec.build(CustomMapFixture.document.serialize)
options = {'map' => entry.id, GameRoomSessionContent::OPTION_KEY => entry.payload, 'frag_limit' => 0}
[2, 8].each do |count|
  players = Array.new(count) { |index| "bot:20:#{index + 1}" }
  h = DeathmatchClientTest::Harness.new(players: players, owner: 'Watcher', viewers: ['Watcher'], options: options,
    engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) },
    bot_factory: ->(seat) { GameRoomDeathmatch::Bot.new(seat) })
  begin
    client = h.clients.fetch('Watcher')
    before = client.engine.players.map { |player| [player.x, player.y] }
    h.advance(400)
    engine = client.engine
    assert(client.instance_variable_get(:@bots).length == count, 'smoke did not use every bot seat')
    assert(engine.map.id == entry.id && engine.elapsed_time > 10, 'custom-map engine did not progress')
    assert(engine.players.map { |player| [player.x, player.y] } != before, 'bots did not move')
    assert(engine.players.all? { |player| engine.walkable?(player.x, player.y) }, 'bot escaped collision geometry')
    assert(client.send(:valid_snapshot?, engine.snapshot), 'custom-map bot snapshot is invalid')
    puts "PASS custom map #{count}-bot client smoke: 400 frames, spawns, routing, collision and valid snapshots"
  ensure
    h.close
  end
end

map = codec.resolve(options)
assert(map.ambient.length == 1 && map.doors.length == 1, 'custom objects were lost')
doors = GameRoomDeathmatch::Doors.new(map)
closed = GameRoomDeathmatch::EchoGeometry.reflections(11, 10, 90, 0, map: map, doors: doors)
assert(closed[:taps].any? { |tap| tap[:material] == :door }, 'closed custom door has no reflection')
assert(doors.enter(12, 10) == [0], 'custom door does not open')
opened = GameRoomDeathmatch::EchoGeometry.reflections(11, 10, 90, 0, map: map, doors: doors)
assert(opened[:taps].none? { |tap| tap[:material] == :door }, 'open custom door kept its reflection')
assert(doors.ray_distance(11, 10, 1, 0).infinite?, 'open door blocks the ray')

program = RadarProgramProbe.new
audio = GameRoomDeathmatch::Audio.new(program)
audio.map = map
audio.load
engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4, 4, 20
engine.players[1].x, engine.players[1].y = 4, 8
engine.players.each { |player| player.shield_left = 0 }
audio.update(engine.snapshot, viewer: 0, paused: false)
radars = program.sounds.select { |asset, _, sound| asset == 'deathmatch_radar' && sound.playing? }
assert(radars.length == 1, 'radar cannot acquire a target on a custom map')
audio.silence
engine.players[0].angle = 90
engine.players[1].x, engine.players[1].y = 14, 4
audio.update(engine.snapshot, viewer: 0, paused: false)
assert(program.sounds.none? { |asset, _, sound| asset == 'deathmatch_radar' && sound.playing? }, 'radar sees through custom walls')
audio.close
puts 'PASS custom map objects, door opening, open/closed echo and radar occlusion'
