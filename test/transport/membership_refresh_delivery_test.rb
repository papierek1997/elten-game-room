require_relative '../support/consumed_discovery_invitation'
require_relative '../../lib/game_room_transport'

# The SDK enqueues notifications before user code is called. A prior visit
# must not wake a new table screen or the lobby's presence worker.
%w[participant_joined participant_left discovery_metadata_changed].each do |type|
  with_consumed_invitation do |fixture|
    fixture.endpoint.define_singleton_method(:leave_session) { |_| true }
    assert_equal(:joined, fixture.join)
    old = fixture.endpoint.sessions.fetch(0)
    fixture.endpoint.dispatch_events
    data = {'type' => type, 'participant' => {'id' => 'participant-Carol', 'user' => 'Carol'},
      'reason' => 'left', 'discovery_metadata' => fixture.metadata(41).merge('status' => 'waiting')}
    old.__send__(:apply_event, data)
    assert(fixture.store.deactivate_room(41))
    assert_equal(:joined, fixture.join)
    fresh = fixture.endpoint.sessions.fetch(0)
    transport = GameRoomTransport.new(fixture.program)
    transport.instance_variable_set(:@live_store, fixture.store)
    fixture.store.instance_variable_set(:@changed, transport.method(:live_store_changed))
    presence = 0
    fixture.store.instance_variable_set(:@presence_changed, -> { presence += 1 })
    feed = transport.subscribe_game_session(41)
    begin
      fixture.endpoint.dispatch_events
      assert(!feed.consume_table_change(41) && presence.zero?, "#{type} refreshed the next visit")
      assert_equal(nil, feed.consume_recovery(41))
      fresh.__send__(:apply_event, data)
      fixture.endpoint.dispatch_events
      assert(feed.consume_table_change(41), "#{type} no longer refreshed the current visit")
      assert_equal(type == 'discovery_metadata_changed' ? 0 : 1, presence)
    ensure
      feed.close
    end
  end
end

with_consumed_invitation do |fixture|
  fixture.endpoint.define_singleton_method(:leave_session) { |_| true }
  assert_equal(:joined, fixture.join)
  old = fixture.endpoint.sessions.fetch(0)
  fixture.endpoint.dispatch_events
  # A normal addressed request contains no cards. Delivery is queued by the SDK.
  request = {'type' => 'message', 'seq' => 1, 'message_id' => 'request-before-rejoin',
    'sender_id' => 'participant-Alice', 'sender' => {'id' => 'participant-Alice', 'user' => 'Alice'},
    'visibility' => 'private', 'recipient_user' => 'Bob', 'packet' => {'type' => 'game_room_private',
      'version' => 1, 'session_id' => 109, 'payload' => {'type' => 'private_draw_share', 'action' => 'request'}}}
  old.__send__(:apply_event, request)
  assert(fixture.store.deactivate_room(41))
  assert_equal(:joined, fixture.join)
  fresh = fixture.endpoint.sessions.fetch(0)
  transport = GameRoomTransport.new(fixture.program)
  transport.instance_variable_set(:@live_store, fixture.store)
  fixture.store.instance_variable_set(:@changed, transport.method(:live_store_changed))
  feed = transport.subscribe_game_session(41)
  begin
    fixture.endpoint.dispatch_events
    assert(!fixture.store.private_game_messages_pending?(41, 109))
    assert_equal(nil, feed.consume_game_change(109), 'Discarded old request woke a different visit')
    fresh.__send__(:apply_event, request.merge('message_id' => 'request-after-rejoin'))
    fixture.endpoint.dispatch_events
    assert(fixture.store.private_game_messages_pending?(41, 109))
    assert(feed.consume_game_change(109), 'Current request failed to wake the game')
  ensure
    feed.close
  end
end
puts 'PASS deferred roster and discovery events wake only the originating visit'
