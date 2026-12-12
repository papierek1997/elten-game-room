require_relative '../support/consumed_discovery_invitation'

%w[Bob Other].reverse_each do |user|
  with_consumed_invitation do |fixture|
    replacement = fixture.build_endpoint(user)
    original = fixture.endpoint.method(:discover_sessions)
    fixture.endpoint.define_singleton_method(:discover_sessions) do |**options|
      page = original.call(**options)
      fixture.program.live_sessions = replacement
      fixture.store.start
      page
    end
    stale = begin
      fixture.store.discover_rooms
    rescue GameRoomNetworkErrors::GamePaused
      :interrupted
    end
    assert_equal(:joined, fixture.store.join_room(fixture.table, user))
    assert(fixture.endpoint.sessions.empty?, 'A late page attached the visitor to the previous endpoint')
    assert_equal(1, replacement.sessions.length)
    assert_equal(:interrupted, stale, 'Old rows were returned as a fresh list')
  end
end

with_consumed_invitation do |fixture|
  fixture.store.discover_rooms
  requests = []
  fixture.endpoint.define_singleton_method(:discover_sessions) do |cursor:, **_options|
    requests << cursor
    raise 'Repeated a cursor' if requests.length > 3
    EltenAPI::LiveSessions::DiscoveryPage.new(self, {'items' => [], 'next_cursor' => cursor == 'x' ? 'y' : 'x'})
  end
  begin
    fixture.store.discover_rooms
    raise 'Circular page stream was accepted as the complete list'
  rescue GameRoomNetworkErrors::GamePaused
    assert_equal([nil, 'x', 'y'], requests)
  end
  assert_equal(:joined, fixture.join, 'A partial list evicted the preceding complete discovery')
end
puts 'PASS discovery ownership, late completion and cyclic pagination'
