require_relative '../support/realtime_event_channel'

module ExpressReturnTest
  module_function

  def run(early: true, mode: :peers)
    work = ChannelWork.new
    channel = GameRoomRealtime::EventChannel.new(program: ChannelProgram.new('Bob'), match: 'court',
      viewer: 'Bob', owner: 'Alice', clock: -> { 1.0 }, members: -> { %w[Alice Bob Carol] },
      event_work: work, work: ChannelWork.new, express_action: early ? 'hit' : nil)
    channel.enable_events('court-1', routing: mode)
    session = ChannelSession.new('court-session', 'Bob', %w[Alice Bob Carol])
    channel.instance_variable_set(:@endpoint, ChannelEndpoint.new('Bob'))
    channel.__send__(:attach, session)
    pack = ->(n, action = 'hit', epoch = channel.epoch) {
      GameRoomRealtime::Protocol.encode(match: 'court', epoch: epoch, sequence: n,
        kind: 'event', body: { 'action' => action, 'side' => 2, 'turn' => n })
    }
    yield channel, session, work, pack, GameRoomRealtime::EventChannel::EXPRESS_PREFIX
  ensure
    channel&.close
  end
end

ExpressReturnTest.run do |channel, session, work, pack, prefix|
  one, two, three = (1..3).map { |n| pack.call(n) }
  channel.required_members = %w[Alice Carol]
  assert(channel.send_express_event(one))
  assert_equal([[prefix + one, %w[Alice Carol]]], session.sent, 'fast return did not reach all current peers immediately')
  assert(!session.reliable_sent, 'RPC ran on the frame')
  work.finish
  assert_equal([[one, %w[Alice Carol]]], session.reliable_sent, 'regular delivery was bypassed')

  # Peer-to-peer from another guest, not just from the room owner.
  session.deliver('Carol', prefix + two)
  session.deliver('Visitor', prefix + one)
  session.deliver('Carol', prefix + pack.call(1, 'point'))
  session.deliver('Carol', prefix + pack.call(1, 'hit', 'other epoch'))
  assert(channel.take_events.empty?, 'invalid sender, action, epoch or ordering reached the game')
  2.times { session.deliver('Carol', prefix + one) }
  assert_equal(['carol'], channel.take_events.map(&:first))
  session.deliver('Carol', prefix + two)
  assert(channel.take_events.empty?, 'a sender got ahead of an unconfirmed action')
  2.times { session.deliver_event('Carol', one) }
  session.deliver('Carol', prefix + one)
  assert(channel.take_events.empty?, 'the second copy replayed a contact')
  session.deliver_event('Carol', two) # Entirely lost fast datagram.
  session.deliver('Carol', prefix + two)
  assert_equal([2], channel.take_events.map { |_, packet| packet['n'] })
  session.deliver('Carol', prefix + three)
  session.deliver_event('Carol', pack.call(3, 'goal'))
  assert(channel.instance_variable_get(:@reconnect_requested) && channel.take_events.empty?,
    'contradictory copies must trigger existing rally recovery')
end

ExpressReturnTest.run do |channel, session, _work, pack, prefix|
  # A delayed optional copy from an old session cannot move the new ball.
  session.deliver('Carol', prefix + pack.call(1))
  assert_equal(1, channel.take_events.length)
  replacement = ChannelSession.new('fresh-court', 'Bob', %w[Alice Bob Carol])
  channel.__send__(:attach, replacement)
  fresh = pack.call(1)
  session.deliver('Carol', prefix + fresh)
  assert(channel.take_events.empty?)
  replacement.deliver_event('Carol', fresh)
  assert_equal(1, channel.take_events.length, 'old unconfirmed entry suppressed a fresh return')
  # A missing reliable sequence still triggers recovery, even if an extra
  # datagram suggested that the next contact was delivered.
  replacement.deliver('Carol', prefix + pack.call(3))
  assert(channel.take_events.empty?)
  replacement.deliver_event('Carol', pack.call(3))
  assert(channel.instance_variable_get(:@reconnect_requested))
end

ExpressReturnTest.run do |channel, session, work, pack, _|
  session.define_singleton_method(:send_unreliable) { |*, **| raise EltenAPI::Communication::PeerUnavailable }
  assert(channel.send_express_event(pack.call(1)), 'optional send failure cancelled a valid return')
  work.finish; channel.tick
  assert_equal(1, session.reliable_sent.size)
  assert(!channel.instance_variable_get(:@reconnect_requested))
  channel.required_members = %w[Alice Carol]
  session.participants.pop
  session.define_singleton_method(:send_unreliable) { |*, **| raise 'should not send to a partial roster' }
  assert(channel.send_express_event(pack.call(2)))
  assert_equal(1, session.reliable_sent.size, 'partial recipient set was treated as successful delivery')
end

[[false, :peers], [true, :owner]].each do |early, mode|
  ExpressReturnTest.run(early: early, mode: mode) do |channel, session, work, pack, prefix|
    data = pack.call(1)
    session.deliver('Alice', prefix + data)
    assert(channel.take_events.empty?)
    assert(channel.send_express_event(data))
    work.finish
    assert(session.sent.empty? && session.reliable_sent.size == 1, 'other games acquired a duplicate send')
  end
end
puts 'PASS authenticated returns, both arrival orders, loss, reordering, conflicts, recipient checks and opt-in isolation'
