require_relative '../../support/deathmatch_lms'
require_relative '../../support/ui'
require_relative '../../../lib/game_surfaces'
require_relative '../../../lib/game_surfaces/deathmatch_surface'
require_relative '../../../lib/deathmatch/bot'
$game_room_test_user = 'Alice'

h = DeathmatchLMSTest::Harness.new(users: %w[Alice Bob Carol], options: {'mode' => 'deathmatch', 'frag_limit' => 0})
begin
  h.hit(1, 0)
  h.respawn(0)
  host, guest = h.clients.values_at('Alice', 'Carol')
  old_state = h.native_bus.sessions['Alice'].sent.reverse.find { |data, _| JSON.parse(data).dig('d', 'action') == 'snapshot' }.first
  old_input = h.native_bus.sessions['Bob'].sent.last.first
  old_fire = h.native_bus.sessions['Bob'].instance_variable_get(:@reliable_sent).find { |data, _| JSON.parse(data).dig('d', 'command') == 'fire' }.first
  stale = Marshal.load(Marshal.dump(guest.snapshot))
  h.native_bus.sessions['Alice'].drop = true
  h.leave('Bob')
  assert(guest.snapshot['p'][1][3] == 0 && stale['p'][1][3] > 0, 'Departure did not project onto a stale snapshot without mutation')
  assert(h.audios['Carol'].updates.last.first['p'][1][3] == 0, 'Stale audio/radar still sees departed Bob alive')
  surface = GameSurfaces::DeathmatchSurface.new(h.game.surface_spec(h.replay, 'Alice'))
  stale['p'][0][0..2], stale['p'][1][0..2], stale['p'][2][0..2] = [4, 4, 0], [4, 8, 0], [25, 20, 0]
  surface.present(stale, '')
  assert(!surface.send(:nearest_target, stale['p'][0]).include?('Bob'), 'Locator selected a departed player from a stale snapshot')
  engine = host.engine
  engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4, 4, 0
  engine.players[1].x, engine.players[1].y = 4, 8
  engine.players[2].x, engine.players[2].y = 25, 20
  assert(GameRoomDeathmatch::Engine.target_in_aim(engine.players, 0, map: engine.map, radar: true).nil?, 'Radar still targets the inactive character')
  assert(!GameRoomDeathmatch::Bot.new(0).input(engine, 0.1)[:fire], 'Bot attacks the inactive character')
  h.native_bus.sessions['Alice'].drop = false
  h.enter('Bob')
  h.join_game('Bob')
  h.advance(15)
  assert(h.replay.state[:scores][1] == 0, 'Actual engine frag survived return')
  before = Marshal.dump(host.engine.snapshot)
  2.times do
    h.native_bus.sessions['Alice'].deliver('Bob', old_input)
    h.native_bus.sessions['Alice'].deliver_event('Bob', old_fire)
    h.native_bus.sessions['Carol'].deliver('Alice', old_state)
  end
  h.advance(2, seconds: 0)
  assert(Marshal.dump(host.engine.snapshot) == before, 'Previous occupancy input/fire changed the reused seat')
  assert(guest.snapshot['p'][1][8] == 0, 'Previous occupancy snapshot restored the old frag')
  assert(h.native_bus.sessions['Alice'].sent.all? { |data, _| data.bytesize <= GameRoomRealtime::Protocol::MAX_BYTES }, 'Seat lifecycle enlarged packets beyond the existing cap')
  h.assert_agreement
ensure
  h.close
end

h = DeathmatchLMSTest::Harness.new
begin
  h.transfer_to('Bob')
  h.leave('Alice')
  assert(GameRoomParticipants.bot?(h.replay.players[0]), 'Transferred owner departure did not create the two-human replacement')
  h.hit(1, 0)
  assert(h.replay.state[:kill_sequence] == 1 && h.room.events('Bob').last['__authority_user'] == 'Bob', 'New owner cannot commit after the first native seat is a game-owned bot')
  h.enter('Alice')
  h.join_game('Alice')
  assert(h.replay.players[0] == 'Alice' && h.replay.state[:lives][0] == 0, 'Former owner cannot return with fresh waiting state')
  h.assert_agreement
ensure
  h.close
end

[false, true].each do |invited|
  h = DeathmatchSessionTest::Harness.new(users: %w[Alice Bob Carol Dave Eve Frank Grace], bots: 1, options: {'frag_limit' => 0})
  begin
    h.advance(40)
    h.enter('Newcomer', invited: invited)
    h.surfaces['Newcomer'].on_deathmatch_command.call('join')
    h.advance(60)
    replay = h.room.replay('Alice')
    assert(replay.players.length == 8 && replay.players[7] == 'Newcomer' && replay.state[:scores][7] == 0 && replay.state[:deaths][7] == 0, 'Seven humans plus one bot did not admit a fresh eighth human')
    assert(replay.accepted_events.count { |event| event['action'] == 'dm_score_reset' } == 1, 'Bot takeover did not reset exactly once')
    assert(h.room.replay('Newcomer').to_h == replay.to_h, 'Admitted eighth human has a different accepted history')
  ensure
    h.close
  end
end
puts 'PASS real kill, stale audio/radar/locator, old occupancy packets, owner handover/departure/return and discovery/invitation seven-human bot takeover'
