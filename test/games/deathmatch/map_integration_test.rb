require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/engine'
require_relative '../../../lib/deathmatch/maps'
require_relative '../../../lib/deathmatch/audio'

maps = GameRoomDeathmatch::Maps.all
raise 'Original and objective map catalog is incomplete' unless maps.length == 44
maps.each do |map|
  h = DeathmatchClientTest::Harness.new(players: %w[Alice Bob Carol Dan Eve Frank Gina Hank], viewers: [], native: true,
    engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
  h.replay.state[:options]['map'] = map.id
  h.add('Alice')
  h.add('Bob')
  h.advance(10)
  host, guest = h.clients.values_at('Alice', 'Bob')
  raise "Host did not select #{map.id}" unless host.engine.map.equal?(map)
  raise "Eight-player snapshot rejected for #{map.id}" unless guest.snapshot && guest.snapshot['p'].length == 8 && guest.snapshot['p'].all? { |row| row.length == 15 }
  %w[d l].each do |key|
    raise "World state #{key} lost on #{map.id}" unless guest.snapshot[key] == host.snapshot[key]
  end
  raise "Invalid spawn on #{map.id}" unless host.engine.players.all? { |player| map.walkable?(player.x, player.y) }
  raise "Map mismatch on #{map.id}" unless guest.snapshot['p'].map { |p| p.first(5) } == host.snapshot['p'].map { |p| p.first(5) }
  host.engine.step(0.2, inputs: (0..7).to_h { |seat| [seat, {forward: 1, fire: true}] })
  state = host.engine.snapshot
  raise "Movement escaped #{map.id}" unless host.engine.players.all? { |player| map.walkable?(player.x, player.y) }
  raise "Combat snapshot invalid on #{map.id}" unless guest.send(:valid_snapshot?, state)
  body = {'action' => 'snapshot', 'g' => 1, 'r' => host.instance_variable_get(:@roster), 'paused' => false, 'state' => state}
  packet = host.send(:encode_packet, body, kind: 'state', sequence: 100)
  raise "Eight-player packet exceeds limit on #{map.id}" unless packet.bytesize <= GameRoomRealtime::Protocol::MAX_BYTES
  h.close
end
if defined?(BinaryRulesLoad)
  %w[lib/deathmatch/engine.rb lib/deathmatch/client.rb lib/deathmatch/audio.rb lib/deathmatch/maps.rb lib/deathmatch/maps_data.rb lib/deathmatch/clocktower_wider_data.rb].each do |path|
    raise "Package loader bypassed #{path}" unless BinaryRulesLoad.instance_variable_get(:@loaded)[File.join(BinaryRulesLoad::ROOT, path)]
  end
end
puts "PASS #{maps.length} maps through real eight-player Engine and native EventChannel: safe spawns, movement, shooting, snapshot validation and packet budget"
