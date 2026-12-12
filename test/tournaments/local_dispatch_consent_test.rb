require_relative '../support/tournament_dispatch'
include TournamentDispatchSupport

# A later declaration for an earlier fixture cannot evict an existing
# proposal.
with_fixture(game: 'tic_tac_toe', names: %w[Organizator Beta Gamma], rematch: false) do |fixture|
  backend = fixture.backend
  record = backend.accept(preview: backend.preview(publication_ref: fixture.reference,
    base_seats: fixture.base, intent_id: 'honor-proposal'))
  intent = record['preview']['intent_id']
  matches = record['evidence']['plan']['matches']
  fixture.now = matches.first['windows'].first['opens'] + 1
  with_dispatch(fixture, record, 'Organizator') do |d|
    d.configure(intent_id: intent, max_tables: 1, consent_before_table: true)
  end
  actors = matches.last['players'].map { |player| player['username'] }
  later = (%w[Organizator Beta Gamma] - actors).fetch(0)
  actors.each { |actor| with_dispatch(fixture, record, actor) { |d| d.available(intent_id: intent, available: true) } }
  first = nil
  with_dispatch(fixture, record, actors.first) do |d|
    assert_equal(:awaiting_consent, d.advance(intent_id: intent)[:state])
    first = d.snapshot(intent_id: intent)['proposal']
    assert_equal(:awaiting_consent, d.accept(intent_id: intent)[:state])
  end
  with_dispatch(fixture, record, later) do |d|
    d.available(intent_id: intent, available: true)
    assert_equal(:waiting, d.advance(intent_id: intent)[:state], 'A new player must wait for the pending proposal')
  end
  chosen = nil
  with_dispatch(fixture, record, actors.last) do |d|
    assert_equal(:confirmed, d.accept(intent_id: intent, expected_proposal: first['token'])[:state])
    chosen = d.snapshot(intent_id: intent).fetch('candidates').first
    assert_equal(first['players'], chosen['players'])
  end
  2.times { actors.each { |name| with_dispatch(fixture, record, name) { |d| d.advance(intent_id: intent) } } }
  assert_equal(1, dispatch_state(fixture)['native']['cores'].size)
  assert_equal(first['players'], dispatch_state(fixture)['executions'].values.first['request']['players'].map { |p| p['account'] })
end
puts 'PASS earlier fixture becoming available does not displace a pending match'
