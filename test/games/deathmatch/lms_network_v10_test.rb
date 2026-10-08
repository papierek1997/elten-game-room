require_relative '../../support/deathmatch_lms'
$game_room_test_user = 'Alice'
h = DeathmatchLMSTest::Harness.new
begin
  assert(h.announcements.values.all? { |texts| texts == ['Round 1 started. Everyone has 3 lives.'] }, 'Initial round was not announced to all clients')
  h.advance(3)
  assert(h.announcements.values.all? { |texts| texts.length == 1 }, 'Repeated frames/replay duplicated the initial round announcement')
  h.hit(1, 0)
  assert(h.replay.state[:lives] == [2, 3], 'Guest kill did not consume the host life')
  h.assert_agreement
  h.respawn(0)
  h.enter('Carol')
  h.join_game('Carol')
  assert(h.replay.state[:lives] == [2, 3, 0], 'Late entrant did not wait')
  waiting = h.clients['Alice'].engine.players[2].to_a
  h.surfaces['Carol'].controls = {forward: 1, fire: true, commands: ['jump', 'reload']}
  h.advance(10)
  assert(h.clients['Alice'].engine.players[2].to_a == waiting, 'Waiting entrant moved or attacked')
  h.end_round
  h.assert_agreement
  assert(h.replay.state.values_at(:round, :round_winner, :round_scores) == [1, 0, [1, 0, 0]], 'Wrong round winner')
  host = h.clients['Alice']
  engine = host.engine
  deadline = host.instance_variable_get(:@round_restart_at)
  assert(deadline && deadline > h.now, 'Missing round deadline')
  h.now = deadline - 0.01
  h.advance(3, seconds: 0)
  assert(h.replay.state[:round] == 1 && host.context_data['deathmatch_round_start'].nil?, 'Restart before ten seconds')
  h.now = deadline
  h.advance(3, seconds: 0, execute: false)
  assert(h.replay.state[:round] == 1 && host.engine.equal?(engine), 'Local timer changed the round before the accepted start')
  assert(host.context_data['deathmatch_round_start'] == '2:4', 'Ten-second deadline did not propose the next round')
  h.advance(3, seconds: 0)
  assert(h.replay.state.values_at(:round, :lives, :round_phase) == [2, [3, 3, 3], :playing], 'Accepted restart did not reset all lives')
  assert(!host.engine.equal?(engine), 'Accepted restart reused old world')
  expected = GameRoomDeathmatch::Engine.new(player_count: 3, scores: h.replay.state[:scores], deaths: h.replay.state[:deaths],
    kill_sequence: h.replay.state[:kill_sequence], map: engine.map, seed: host.instance_variable_get(:@match).to_i(16))
  expected.configure_professions(h.replay.state[:professions])
  assert(host.engine.snapshot == expected.snapshot, 'Round restart did not restore complete initial world/loadout/spawns, including winner')
  h.assert_agreement
  assert(h.room.events('Alice').map { |e| e['action'] }.count('dm_round_start') == 1, 'Duplicate round start')
  puts 'PASS real guest/host kills -> EventChannel -> SessionRunner -> accepted LMS replay; waiting join, ten-second proposal/commit boundary and full reset'
ensure
  h.close
end
