require_relative '../../support/deathmatch_lms'
$game_room_test_user = 'Alice'
h = DeathmatchLMSTest::Harness.new
begin
  h.hit(0, 1)
  h.respawn(1)
  history = Marshal.dump(h.room.events('Alice'))
  h.leave('Bob')
  assert(GameRoomParticipants.bot?(h.replay.players[1]), 'Two-human departure did not retain the existing replacement policy')
  assert(h.replay.state[:lives] == [3, 2], 'Mid-round replacement reset the departing seat lives')
  assert(Marshal.dump(h.room.events('Alice').reject { |event| event['action'] == 'dm_bot' }) == history, 'Mid-round departure rewrote accepted kills')
  assert(h.room.events('Alice').count { |event| event['action'] == 'dm_bot' } == 1, 'Bot was not added by exactly one accepted event')
  engine = h.clients['Alice'].engine
  assert(engine.remaining_lives(1) == 2 && engine.players[1].deaths == 1, 'Replacement engine lost the accepted life ceiling')
  h.enter('Watcher')
  2.times do |index|
    h.hit(0, 1)
    h.respawn(1) if index.zero?
  end
  h.until_state('Replacement round was not sealed') { h.replay.state[:round_phase] == :intermission }
  assert(h.replay.state[:lives] == [3, 0] && h.replay.state[:round_scores] == [1, 0], 'Bot replacement added lives or blocked round end')
  h.assert_agreement
  puts 'PASS mid-round departure with two humans: existing bot replacement retains remaining lives and immutable kills; replacement can be eliminated and round completes on both clients'
ensure
  h.close
end
