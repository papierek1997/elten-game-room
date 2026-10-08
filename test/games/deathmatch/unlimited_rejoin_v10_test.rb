require_relative '../../support/deathmatch_session'
require_relative '../../support/ui'
require_relative '../../../lib/game_surfaces'
require_relative '../../../lib/game_surfaces/deathmatch_surface'

def join_game(h, name)
  surface = GameSurfaces::DeathmatchSurface.new(h.game.surface_spec(h.room.replay(name), name))
  button = surface.fields.last
  assert(button.label == 'Join game', 'Actual surface did not offer Join game')
  surface.on_deathmatch_command = h.surfaces[name].on_deathmatch_command
  button.trigger(:press)
end

$game_room_test_user = 'Alice'
h = DeathmatchSessionTest::Harness.new(users: %w[Alice Bob Carol Dave Eve Frank Grace Heidi], options: {'frag_limit' => 0})
begin
  h.advance(100)
  h.room.write('Alice', [{'action' => 'dm_kill', 'value' => '1:1:0'}, {'action' => 'dm_kill', 'value' => '2:0:1'}])
  h.clients['Alice'].instance_variable_set(:@engine, nil)
  h.advance(3)
  before_events = Marshal.dump(h.room.events('Alice'))
  h.leave('Bob')
  assert(h.room.replay('Alice').state[:active][1] == false, 'Active runner did not deactivate departed Bob')
  h.enter('Bob')
  assert(h.game.surface_spec(h.room.replay('Bob'), 'Bob').can_join, 'Eight seats hid returning player Join game')
  join_game(h, 'Bob')
  200.times do
    h.advance
    break if h.room.replay('Bob').players[1] == 'Bob'
  end
  h.advance(100)
  replay = h.room.replay('Bob')
  assert(replay.players[1] == 'Bob' && replay.players.length == 8, 'Returning player did not reclaim original bot seat')
  assert(replay.state[:scores][1] == 0 && replay.state[:deaths][1] == 0, 'Return retained frags/deaths')
  assert(Marshal.dump(h.room.events('Alice').first(2)) == before_events, 'Return rewrote history')
  host = h.clients['Alice']
  host.engine.players[1].x, host.engine.players[1].y, host.engine.players[1].angle = 4, 4, 0
  h.advance(4)
  before = host.engine.players[1].y
  h.surfaces['Bob'].controls[:forward] = 1
  h.advance(5)
  assert(host.engine.players[1].y > before, 'Reclaimed human cannot move through EventChannel')
  assert(h.room.replay('Alice').state == h.room.replay('Bob').state, 'Rejoin replays diverged')
  puts 'PASS original eight-seat return: game-event reclaim, fresh score, immutable history and movement through EventChannel'
  h.leave('Bob')
  h.enter('Newcomer', invited: true)
  assert(h.game.surface_spec(h.room.replay('Newcomer'), 'Newcomer').can_join, 'Full table bot takeover was hidden')
  join_game(h, 'Newcomer')
  200.times do
    h.advance
    break if h.room.replay('Newcomer').players[1] == 'Newcomer' && h.room.replay('Newcomer').state[:scores][1] == 0
  end
  h.advance(100)
  replay = h.room.replay('Newcomer')
  assert(replay.players[1] == 'Newcomer' && replay.state[:scores][1] == 0 && replay.state[:deaths][1] == 0, 'Fresh takeover failed to reset the bot seat')
  assert(replay.state[:kill_sequence] == 2 && replay.accepted_events.count { |e| e['action'] == 'dm_score_reset' } == 2, 'Each new occupancy did not reset once or broke kill sequence')
  assert(h.room.replay('Alice').state == replay.state, 'Fresh takeover reset differs between clients')
  assert(h.clients['Alice'].engine.players[1].kills == 0 && h.clients['Newcomer'].snapshot['p'][1][9] == 0, 'Reset absent from engine/snapshot')
  assert(!h.game.surface_spec(replay, 'Bob').can_join, 'Full eight-human table offers Join game')
  assert(Marshal.dump(h.room.events('Alice').first(2)) == before_events, 'Fresh takeover rewrote prior kills')
  puts 'PASS unlimited runner and EventChannel: every eight-seat return/takeover resets once; eight humans refuse'
ensure
  h.close
end

h = DeathmatchSessionTest::Harness.new(options: {'frag_limit' => 0})
begin
  h.advance(100)
  h.enter('Carol')
  join_game(h, 'Carol')
  h.advance(100)
  assert(h.room.replay('Carol').players == %w[Alice Bob Carol], 'Free seat did not use dm_join')
  h.leave('Carol')
  h.enter('Carol')
  assert(h.clients['Carol'].instance_variable_get(:@side).nil?, 'Late returner entered without a fresh Join game')
  join_game(h, 'Carol')
  h.advance(100)
  assert(h.clients['Carol'].instance_variable_get(:@side) == 2, 'Late returner did not reclaim its seat after Join game')
  h.leave('Bob')
  h.enter('Bob')
  join_game(h, 'Bob')
  h.advance(200)
  assert(h.room.replay('Bob').players == %w[Alice Bob Carol], 'Reclaim did not take priority over free seat')
  puts 'PASS free-seat admission, late-entrant return and original-seat priority with capacity available'
ensure
  h.close
end
