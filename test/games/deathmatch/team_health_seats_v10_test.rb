require_relative '../../support/deathmatch_session'
require_relative '../../support/ui'
require_relative '../../../lib/game_surfaces'
require_relative '../../../lib/game_surfaces/deathmatch_surface'
$game_room_test_user = 'Alice'

h = DeathmatchSessionTest::Harness.new(users: %w[Alice Bob Carol Dave], options: {'mode' => 'team'})
begin
  h.advance(40)
  surface = GameSurfaces::DeathmatchSurface.new(h.game.surface_spec(h.replay, 'Alice'))
  spoken = []
  surface.define_singleton_method(:speak) { |text| spoken << text }
  snapshot = h.clients['Alice'].engine.snapshot
  surface.present(snapshot, '')
  surface.handle_command('team_health')
  assert(spoken.last.include?('Carol'), 'Fixture has no living teammate')
  h.leave('Carol')
  assert(h.replay.state[:active] == [true, true, false, true], 'Departure not accepted')
  surface.update_spec(h.game.surface_spec(h.replay, 'Alice'))
  before = Marshal.dump(snapshot)
  surface.handle_command('team_health')
  assert(spoken.last == 'You 100.', "Departed teammate leaked through stale snapshot: #{spoken.last}")
  assert(Marshal.dump(snapshot) == before, 'Team readout mutated snapshot')
  departed = h.game.custom_game_shortcuts(h.replay, 'Carol').find { |s| s.key == 'h' && s.modifiers == [:shift] }
  assert(departed.action_name == 'hrtf', 'Inactive former player retains team-health shortcut')
  h.enter('Eve')
  h.surfaces['Eve'].on_deathmatch_command.call('join')
  h.advance(40)
  surface.update_spec(h.game.surface_spec(h.replay, 'Alice'))
  surface.present(h.clients['Alice'].engine.snapshot, '')
  surface.handle_command('team_health')
  assert(spoken.last == 'Eve 100. You 100.', 'Reused allied place is missing or retains old name')
ensure
  h.close
end
puts 'PASS accepted Team departure hides stale allied health and makes the former player an observer; reused seat reads the new ally'
