require_relative '../support/consumed_discovery_invitation'

def discovered(fixture, generation = 1)
  data = fixture.discovery(41).merge('invitation' => fixture.packet(41, generation).slice('invitation_id', 'generation'))
  native = EltenAPI::LiveSessions::DiscoveredSession.new(fixture.endpoint, data)
  fixture.table.merge('__discovered_session' => native)
end

with_consumed_invitation do |f|
  first = f.deliver.fetch('__native_invitation')
  f.deliver(42, 1, app_id: 92)
  f.join_error = EltenAPI::LiveSessions::TimeoutError.new('Unconfirmed refusal')
  assert_raises(EltenAPI::LiveSessions::TimeoutError) { f.store.reject_discovered_invitation(discovered(f)) }
  assert_equal([91, 92], f.store.pending_invitations.map { |r| r['__id'] }.sort)
  f.join_error = nil
  assert(f.store.reject_discovered_invitation(discovered(f)))
  assert(first.pending?, 'The SDK wrapper itself is not changed by a discovery refusal')
  f.store.send(:receive_invitation, first, source: f.endpoint)
  assert_equal([92], f.store.pending_invitations.map { |r| r['__id'] },
    'Discovery refusal left a stale invitation in the game store')
  f.deliver(41, 2, app_id: 93)
  assert_equal([92, 93], f.repo.pending_for('Bob', tables: [f.table, f.table(42)]).map(&:id).sort,
    'The old refusal either reappeared or hid a new invitation')
  assert_equal([:reject, :reject], f.calls.map(&:first), 'A confirmed refusal sent a second network request')
end

with_consumed_invitation do |f|
  first = f.deliver.fetch('__native_invitation')
  original = f.endpoint.method(:discovery_request)
  f.endpoint.define_singleton_method(:discovery_request) do |operation, parameters, **options|
    result = original.call(operation, parameters, **options)
    f.deliver(41, 2) if operation == :reject
    result
  end
  assert(f.store.reject_discovered_invitation(discovered(f)))
  f.store.send(:receive_invitation, first, source: f.endpoint)
  current = f.store.pending_invitations.map { |row| row.fetch('__native_invitation').generation }
  assert_equal([2], current, 'Refusal of the old invitation disturbed its replacement')
  assert_equal([:reject], f.calls.map(&:first))
end

puts 'PASS discovery refusal: retry, native queue, new invitation, distinct room, single acknowledged request'
