require_relative '../../support/deathmatch_lms'
$game_room_test_user = 'Alice'
h = DeathmatchLMSTest::Harness.new
begin
  5.times do |round|
    h.end_round
    h.assert_agreement
    assert(h.replay.state[:round_scores] == [round + 1, 0], 'Round point duplicated or lost')
    assert(h.replay.finished? == (round == 4), 'Client match finished at the wrong boundary')
    if round < 4
      h.now = h.clients['Alice'].instance_variable_get(:@round_restart_at)
      h.advance(3, seconds: 0)
      assert(h.replay.state[:round] == round + 2, 'Intermediate round failed to restart')
      h.advance(5)
    end
  end
  assert(h.replay.winner == 'Alice' && h.replay.history.count { |entry| entry.kind == :result } == 1, 'Wrong or duplicate final winner')
  events = Marshal.dump(h.room.events('Alice'))
  h.advance(20, seconds: 1)
  assert(Marshal.dump(h.room.events('Alice')) == events, 'Finished client wrote another round')
  assert(h.clients.values.all? { |client| client.context_data.values.compact.empty? }, 'Finished client still proposes an action')
  assert(h.room.events('Alice').count { |event| event['action'] == 'dm_round_start' } == 4, 'Match contains a sixth round')
  puts 'PASS fifteen real Engine kills through host input and SessionRunner: five round wins, identical two-client final winner, one result and no post-match restart'
ensure
  h.close
end
