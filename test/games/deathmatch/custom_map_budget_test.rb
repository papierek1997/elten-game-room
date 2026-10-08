require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/map_editor/document'

document = GameRoomDeathmatch::MapEditor::Document.new(name: 'Door budget regression', width: 100, height: 100)
document.fill_rectangle([30, 30], [69, 69], '1')
entry = GameRoomDeathmatch::CustomMaps.build(document.serialize)
assert(entry.error == 'doors', "Oversized runtime door state was accepted: #{entry.error.inspect}")
game = GameRoomGames::Deathmatch.new
options = {'map' => entry.id, GameRoomSessionContent::OPTION_KEY => entry.payload}
assert(game.options_error(game.normalize_options(options)).include?('doors'), 'Map error does not explain the door limit')
puts 'PASS compressed but oversized map is rejected before starting a session'

codec = GameRoomDeathmatch::CustomMaps
document = GameRoomDeathmatch::MapEditor::Document.new(name: 'Boundary map', width: 1000, height: 64)
document.fill_unused('1')
codec::MAX_DOORS.times { |x| document.paint(x, 0, '-1') }
entry = codec.build(document.serialize)
assert(entry.error.nil?, "Exact door limit was rejected: #{entry.error}")
document.toggle_door(500, 1)
assert(codec.build(document.serialize).error == 'doors', 'Explicit and implicit doors did not share a limit')
document.paint(0, 0, '1')
assert(codec.build(document.serialize).error.nil?, 'Explicit door at the total limit was rejected')

options = {'map' => entry.id, GameRoomSessionContent::OPTION_KEY => entry.payload}
players = %w[Alice Bob Carol Dave Eve Fred Gina Hank]
h = DeathmatchClientTest::Harness.new(players: players, viewers: players,
  options: options, engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  host = h.clients['Alice']
  host.engine.players.each do |player|
    player.x, player.y, player.angle = 998.1234, 62.5678, 359.999
    player.reload_left, player.shield_left = 1.5678, 1.4567
    player.kills = player.deaths = 9999
  end
  h.advance(3)
  packets = h.channels['Alice'].sent.map { |data| JSON.parse(data) }.select { |packet| packet.dig('d', 'action') == 'snapshot' }
  assert(packets.all? { |packet| packet['d']['state']['p'].length == 8 }, 'Door budget trimmed a player')
  assert(h.channels['Alice'].sent.all? { |data| data.bytesize <= GameRoomRealtime::Protocol::MAX_BYTES }, 'Boundary map exceeded the packet cap')
  assert(h.clients['Bob'].snapshot['d'].length == (codec::MAX_DOORS + 3) / 4, 'Guest lost door state')
  assert(h.clients['Bob'].snapshot['p'][0][0] > 900, 'Guest rejected wide-map state')
  puts 'PASS door-limit boundary, mixed doors and eight-player large-coordinate snapshots'
ensure
  h.close
end
