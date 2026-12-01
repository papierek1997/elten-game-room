require_relative '../support/consumed_discovery_invitation'

# The actual host SDK queues the close notification. The user can return to
# the same game before its old close callback is dispatched.
def deliver_to_visit(native, stamp)
  [[1, 'private', 'game_room_private'], [2, 'public', 'game_room_preview']].each do |seq, visibility, type|
    native.__send__(:apply_event, {
      'type' => 'message', 'seq' => seq, 'message_id' => "#{stamp}-#{seq}",
      'sender_id' => 'participant-Alice', 'sender' => {'id' => 'participant-Alice', 'user' => 'Alice'},
      'visibility' => visibility, 'recipient_user' => 'Bob',
      'packet' => {'type' => type, 'version' => 1, 'session_id' => 109, 'payload' => {'request' => stamp}}
    })
  end
end

[true, false].each do |drain_close|
  with_consumed_invitation do |f|
    assert_equal(:joined, f.join)
    old = f.endpoint.sessions.fetch(0)
    deliver_to_visit(old, 'before leaving')
    f.endpoint.dispatch_events
    assert(f.store.private_game_messages_pending?(41, 109))
    f.endpoint.define_singleton_method(:leave_session) { |_| false }
    begin
      f.store.deactivate_room(41)
      raise 'Missing refusal'
    rescue GameRoomNetworkErrors::UncertainWrite
    end
    assert(f.store.private_game_messages_pending?(41, 109), 'Unconfirmed exit erased the current visit')
    f.endpoint.define_singleton_method(:leave_session) { |_| true }
    assert(f.store.deactivate_room(41))
    f.endpoint.dispatch_events if drain_close
    assert_equal(:joined, f.join)
    fresh = f.endpoint.sessions.fetch(0)
    assert(!fresh.equal?(old), 'Expected a new membership of the same room')
    deliver_to_visit(fresh, 'after returning')
    f.endpoint.dispatch_events
    [f.store.take_private_game_messages(41, 109), f.store.take_game_previews(41, 109)].each do |rows|
      assert_equal(['after returning'], rows.map { |r| r[:payload]['request'] },
        "Previous visit leaked into new inputs (early close: #{drain_close})")
    end
  end
end
puts 'PASS membership-scoped messages across refused exit, confirmed exit, late close and rejoin'
