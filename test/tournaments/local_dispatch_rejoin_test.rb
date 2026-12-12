require_relative '../support/tournament_dispatch'
include TournamentDispatchSupport

# A later declaration for an earlier fixture cannot evict an existing
# proposal. Withdrawal and immediate return are not a fresh acceptance.
with_fixture(game: 'tic_tac_toe', names: %w[Organizator Beta], rematch: false) do |fixture|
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
  actors.each { |actor| with_dispatch(fixture, record, actor) { |d| d.available(intent_id: intent, available: true) } }
  first = nil
  with_dispatch(fixture, record, actors.first) do |d|
    assert_equal(:awaiting_consent, d.advance(intent_id: intent)[:state])
    first = d.snapshot(intent_id: intent)['proposal']
    assert_equal(:awaiting_consent, d.accept(intent_id: intent)[:state])
  end
  candidate = nil
  with_dispatch(fixture, record, actors.last) do |d|
    assert_equal(:confirmed, d.accept(intent_id: intent, expected_proposal: first['token'])[:state])
    candidate = d.snapshot(intent_id: intent).fetch('candidates').first
  end
  coordinator = candidate.fetch('coordinator')
  guest = (first['players'] - [coordinator]).first
  with_dispatch(fixture, record, guest.capitalize) do |d|
    assert_equal(:awaiting_invitation, d.advance(intent_id: intent)[:state])
  end
  changed = false
  with_dispatch(fixture, record, coordinator.capitalize) do |d|
    original = d.method(:execution)
    d.define_singleton_method(:execution) do |plan, row, token|
      available(intent_id: intent, available: false)
      available(intent_id: intent, available: true)
      changed = true
      original.call(plan, row, token)
    end
    d.advance(intent_id: intent)
  end
  assert(changed, 'Did not reach the race')
  assert_equal([], dispatch_state(fixture)['native']['cores'], 'Old consent authorized the match')
  assert_equal({}, dispatch_state(fixture)['executions'], 'An expired proposal claimed the fixture')
  with_dispatch(fixture, record, coordinator.capitalize) do |d|
    assert_equal(:awaiting_consent, d.advance(intent_id: intent)[:state])
    fresh = d.snapshot(intent_id: intent)['proposal']
    assert(fresh['token'] != first['token'], 'Previous proposal survived a rejoin')
    assert_equal([], fresh['accepted'])
    assert_equal(:awaiting_consent, d.accept(intent_id: intent, expected_proposal: fresh['token'])[:state])
  end
  with_dispatch(fixture, record, guest.capitalize) { |d| assert_equal(:confirmed, d.accept(intent_id: intent)[:state]) }
  2.times { actors.each { |name| with_dispatch(fixture, record, name) { |d| d.advance(intent_id: intent) } } }
  assert_equal(1, dispatch_state(fixture)['native']['cores'].size)
end
puts 'PASS an immediate rejoin cannot revive old consent at reservation'
