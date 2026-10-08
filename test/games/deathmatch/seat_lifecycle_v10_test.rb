require_relative '../../support/deathmatch_session'
require_relative '../../support/ui'
require_relative '../../../lib/game_surfaces'
require_relative '../../../lib/game_surfaces/deathmatch_surface'
$game_room_test_user = 'Alice'

[%w[Alice Bob Carol], %w[Alice Bob]].each do |users|
  h = DeathmatchSessionTest::Harness.new(users: users, options: {'frag_limit' => 0})
  begin
    h.advance(30)
    h.room.write('Alice', [{'action' => 'dm_kill', 'value' => '1:1:0'}, {'action' => 'dm_kill', 'value' => '2:0:1'}])
    h.clients['Alice'].instance_variable_set(:@engine, nil)
    h.advance(3)
    old = Marshal.dump(h.room.events('Alice'))
    engine = h.clients['Alice'].engine
    engine.players[0].health = 63
    engine.players[1].health = 42
    h.leave('Bob')
    h.advance(20)
    replay = h.room.replay('Alice')
    if users.length == 3
      assert(!GameRoomParticipants.bot?(replay.players[1]), 'Three-human departure still adds a bot')
      assert(replay.state[:active] == [true, false, true], 'Departure did not deactivate the stable seat')
      assert(replay.state.values_at(:scores, :deaths) == [[1, 0, 0], [1, 0, 0]], 'Departed player keeps a live score')
      assert(h.room.replay('Carol').to_h == replay.to_h, 'Clients disagree about departure')
      h.advance(100, seconds: 0.1)
      assert(engine.players[1].health == 0, 'Inactive character respawned')
      assert(h.audios['Carol'].updates.last.first['p'][1][3] == 0, 'Departed character is alive in remote audio')
      surface = GameSurfaces::DeathmatchSurface.new(h.game.surface_spec(replay, 'Alice'))
      assert(!surface.send(:scores_text).include?('Bob'), 'Departed character remains in Shift+S')
      assert(!h.game.participant_scores(replay).key?('Bob'), 'Departed character remains in final scoreboard')
    else
      assert(GameRoomParticipants.bot?(replay.players[1]), 'Two-human departure lost bot replacement')
      assert(replay.accepted_events.last['action'] == 'dm_bot', 'Replacement is not an accepted game event')
      assert(engine.players[1].health == 42 && engine.players[1].kills == 1 && engine.players[1].deaths == 1, 'Two-human bot did not keep the current character and score')
    end
    assert(engine.equal?(h.clients['Alice'].engine) && engine.players[0].health == 63, 'Departure reset the other player/world')
    assert(Marshal.dump(h.room.events('Alice').first(2)) == old, 'Departure mutated old kills')
    h.enter('Bob')
    assert(h.surfaces['Bob'].on_deathmatch_command.call('join'), 'Return did not offer Join game')
    h.advance(80)
    replay = h.room.replay('Bob')
    assert(replay.players[1] == 'Bob' && replay.state[:active][1], 'Return did not reclaim the same index')
    assert([replay.state[:scores][1], replay.state[:deaths][1]] == [0, 0], 'Return retained frags/deaths')
    assert(replay.accepted_events.count { |event| event['action'] == 'dm_score_reset' } == 1, 'Return did not reset exactly once')
    assert(engine.equal?(h.clients['Alice'].engine) && engine.players[0].health == 63, 'Return reset other players')
    assert(h.room.replay('Alice').to_h == replay.to_h, 'Clients disagree about return')
  ensure
    h.close
  end
end

h = DeathmatchSessionTest::Harness.new(options: {'frag_limit' => 0})
begin
  h.advance(20)
  h.enter('Carol')
  h.surfaces['Carol'].on_deathmatch_command.call('join')
  h.advance(50)
  h.leave('Carol')
  h.enter('Dave')
  h.surfaces['Dave'].on_deathmatch_command.call('join')
  h.advance(50)
  replay = h.room.replay('Alice')
  assert(replay.players == %w[Alice Bob Dave] && replay.state[:active].all?, 'Late departed place was not reused')
  assert(replay.state[:scores][2] == 0 && replay.state[:deaths][2] == 0, 'Reused place did not start at zero')
  h.leave('Bob')
  h.leave('Dave')
  assert(GameRoomParticipants.bot?(h.room.replay('Alice').players[2]), 'Late entrant departure with two humans did not produce a bot')
ensure
  h.close
end

room = NativeRoomHarness.new(game: GameRoomGames::Uno.new, users: %w[Alice Bob Carol])
room.start
runner = runner_for(room)
begin
  room.as('Bob') { room.transports['Bob'].deactivate_table(table_id: room.table['__id']) }
  step(room, runner)
  assert(GameRoomParticipants.bot?(room.replay('Alice').players[1]), 'UNO automatic replacement changed')
ensure
  runner.close
end
puts 'PASS accepted seat lifecycle: 3 humans, 2 humans, fresh return, late seat reuse, world preservation, two-client agreement and unchanged UNO'
