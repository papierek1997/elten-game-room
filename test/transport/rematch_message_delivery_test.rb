require_relative '../support/consumed_discovery_invitation'

# The old and new screens can each have a final tick on the same membership.
# A read drains only the named match, once, in received order.
with_consumed_invitation do |fixture|
  assert_equal(:joined, fixture.join)
  native = fixture.endpoint.sessions.fetch(0)
  [[109, 'old'], [110, 'first'], [110, 'second']].each_with_index do |(id, stamp), index|
    [['private', 'game_room_private'], ['public', 'game_room_preview']].each_with_index do |(visibility, type), offset|
      sequence = 2 * index + offset + 1
      native.__send__(:apply_event, {'type' => 'message', 'seq' => sequence, 'message_id' => "m#{sequence}",
        'sender_id' => 'participant-Alice', 'sender' => {'id' => 'participant-Alice', 'user' => 'Alice'},
        'visibility' => visibility, 'recipient_user' => 'Bob',
        'packet' => {'type' => type, 'version' => 1, 'session_id' => id, 'payload' => {'request' => stamp}}})
    end
  end
  fixture.endpoint.dispatch_events
  [:take_private_game_messages, :take_game_previews].each do |read|
    consume = ->(id) { fixture.store.public_send(read, 41, id).map { |message| message[:payload].fetch('request') } }
    assert_equal([], consume.call(108))
    assert_equal(['old'], consume.call(109))
    assert_equal(%w[first second], consume.call(110))
    assert_equal([], consume.call(110))
  end
end
puts 'PASS an old match cannot consume a new public preview or addressed message'
