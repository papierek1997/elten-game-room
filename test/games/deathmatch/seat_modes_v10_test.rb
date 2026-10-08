require_relative '../../support/deathmatch_lms'
require_relative '../../support/ui'
require_relative '../../../lib/game_surfaces'
require_relative '../../../lib/game_surfaces/deathmatch_surface'
$game_room_test_user = 'Alice'

h = DeathmatchSessionTest::Harness.new(users: %w[Alice Bob Carol Dave], options: {'mode' => 'team'})
begin
  h.advance(40)
  teams = h.replay.state[:teams].dup
  h.leave('Bob')
  replay = h.room.replay('Alice')
  assert(replay.state[:active] == [true, false, true, true], 'Team departure still adds a bot')
  assert(replay.state[:teams] == teams, 'Departure rebalanced remaining teams')
  surface = GameSurfaces::DeathmatchSurface.new(h.game.surface_spec(replay, 'Alice'))
  assert(!surface.send(:scores_text).include?('Bob'), 'Team score readout lists departed Bob')
  h.enter('Eve')
  h.surfaces['Eve'].on_deathmatch_command.call('join')
  h.advance(40)
  replay = h.room.replay('Alice')
  assert(replay.players == %w[Alice Eve Carol Dave], 'Team join did not reuse the inactive seat')
  assert(replay.state[:teams] == teams && replay.state[:teams][1] == 1, 'New entrant did not join the smaller team')
  h.leave('Carol')
  h.enter('Bob')
  h.surfaces['Bob'].on_deathmatch_command.call('join')
  h.advance(40)
  replay = h.room.replay('Alice')
  assert(replay.players == %w[Alice Eve Bob Dave] && replay.state[:teams][2] == 0, 'Returning player kept its old team instead of joining the smaller team')
  assert(replay.state[:scores][2] == 0 && replay.state[:deaths][2] == 0, 'Team return did not start at zero')
  assert(h.room.replay('Bob').to_h == replay.to_h, 'Team clients disagree')
ensure
  h.close
end

h = DeathmatchLMSTest::Harness.new(users: %w[Alice Bob Carol])
begin
  h.hit(1, 0)
  h.respawn(0)
  h.leave('Bob')
  assert(h.replay.state[:lives] == [2, 0, 3] && !h.replay.state[:round_players][1], 'LMS departed player still has lives/eligibility')
  h.enter('Bob')
  h.join_game('Bob')
  assert(h.replay.state[:active][1] && h.replay.state[:lives][1] == 0 && !h.replay.state[:round_players][1], 'LMS returner entered the current round')
  assert(h.replay.state[:scores][1] == 0 && h.replay.state[:deaths][1] == 0 && h.replay.state[:round_scores][1] == 0, 'LMS return retained score')
  assert(h.clients['Alice'].engine.players[1].health == 0, 'Waiting returner spawned early')
  h.leave('Carol')
  h.until_state('Inactive seats blocked LMS end') { h.replay.state[:round_phase] == :intermission }
  assert(h.replay.state[:round_scores] == [1, 0, 0], 'Wrong round winner after departures')
  h.now = h.clients['Alice'].instance_variable_get(:@round_restart_at)
  h.advance(6, seconds: 0)
  assert(h.replay.state[:round] == 2 && h.replay.state[:lives] == [3, 3, 0], 'Next round revived inactive seats or omitted the returner')
  assert(h.replay.state[:round_players] == [true, true, false], 'Next round eligibility includes a departed seat')
  assert(h.clients['Alice'].engine.players.map(&:health) == [100, 100, 0], 'New round did not project activity onto the engine')
  h.assert_agreement
ensure
  h.close
end

h = DeathmatchLMSTest::Harness.new
begin
  h.hit(0, 1)
  h.respawn(1)
  h.leave('Bob')
  assert(GameRoomParticipants.bot?(h.replay.players[1]) && h.replay.state[:lives][1] == 2, 'Two-human LMS bot did not keep its lives')
  h.enter('Bob')
  h.join_game('Bob')
  assert(h.replay.state[:lives][1] == 0 && h.replay.state[:deaths][1] == 0, 'LMS bot reclaim retained lives/deaths')
  h.until_state('Waiting returner blocked LMS end') { h.replay.state[:round_phase] == :intermission }
  h.assert_agreement
ensure
  h.close
end
puts 'PASS Team smaller-team joins without rebalance; LMS inactive out, fresh bot/inactive return, next-round wait, active-only reset and two-client agreement'
