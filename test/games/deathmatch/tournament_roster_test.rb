require_relative '../../support/deathmatch_session'

marker = {'publication_ref'=>{'author'=>'alice','publication_key'=>'dm-test'}, 'schedule_id'=>'a'*64, 'match_id'=>'b'*64,'leg'=>1}
h = DeathmatchSessionTest::Harness.new(tournament_match: marker)
begin
  h.advance(20)
  assert(!h.clients['Alice'].paused, 'Present tournament players never started')
  h.leave('Bob')
  assert_equal(%w[Alice Bob], h.replay.players, 'Departure replaced a tournament contestant')
  assert(h.clients['Alice'].paused, 'Host continued fighting an absent tournament player')
  assert_equal('Waiting for players.', h.surfaces['Alice'].status, 'An absent opponent was described as an absent host')
  assert(!h.replay.finished?, 'Departure counted as a match result')
  h.enter('Carol')
  assert_equal(nil, h.game.join_choice(h.replay,'Carol'), 'Observer can enter a tournament arena')
  assert_equal(nil, h.clients['Carol'].instance_variable_get(:@side))
  assert(h.clients['Alice'].paused, 'Observer silently replaced the missing player')
  assert_equal('Waiting for players.', h.surfaces['Carol'].status)
  h.enter('Bob')
  h.advance(20)
  assert(!h.clients['Alice'].paused, 'Returning tournament player did not resume the match')
  assert_equal('', h.surfaces['Alice'].status)
  assert_equal(%w[Alice Bob], h.replay.players)
  assert_equal([0,0], h.replay.state[:scores])
  assert(h.replay.accepted_events.none? { |event| %w[dm_join dm_leave dm_bot].include?(event['action']) })
ensure
  h.close
end
puts 'PASS Deathmatch tournament departure pauses combat without result, bot or new player; return retains scores'
