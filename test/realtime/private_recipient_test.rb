require_relative '../support/realtime_event_channel'

work,sends = ChannelWork.new,ChannelWork.new
members = %w[Alice Bob Observer]
now = 0.0
channel = GameRoomRealtime::EventChannel.new(program:ChannelProgram.new('Alice'),match:'private',owner:'Alice',viewer:'Alice',
  clock: -> { now },members: -> { members },work:work,event_work:sends,express_action:'hit')
channel.enable_events('power-empires-private-1',membership_sequences:true)
4.times { channel.tick; work.finish if work.busy? }
session=channel.instance_variable_get(:@session)
session.participants.replace(members.each_with_index.map { |name,i| ChannelParticipant.new(i,name) })
pack = ->(n) { GameRoomRealtime::Protocol.encode(match:'private',epoch:channel.epoch,sequence:n,kind:'event',body:{'id'=>n}) }
assert(!channel.send(pack.call(1), only:''), 'Empty address accepted')
assert(!channel.send_event(pack.call(1), only:'Absent'), 'Missing target accepted')
assert(channel.send(pack.call(1),only:'Bob'))
assert_equal(['Bob'],session.sent.last.last)
assert(channel.send_event(pack.call(1),only:'bOB'))
sends.finish; channel.tick
assert_equal(['Bob'],session.reliable_sent.last.last)
assert(channel.send_event(pack.call(2),only:'Bob'))
members.delete('Bob')
session.participants.delete_if { |p| p.user == 'Bob' }
sends.finish; channel.tick
assert_equal(1,session.reliable_sent.size,'Late departure disclosed a queued private message')
assert(channel.send_event(pack.call(1),only:'Observer'))
sends.finish; channel.tick
assert_equal(['Observer'],session.reliable_sent.last.last)
assert(!channel.send(pack.call(3),only:'Bob'))
members << 'Bob'
deliver = ->(id,n) { session.instance_variable_get(:@event_receiver).call(ChannelMessage.new(ChannelParticipant.new(id,'Bob'),pack.call(n))) }
session.participants << ChannelParticipant.new(40,'Bob')
deliver.call(40,8)
assert_equal([8],channel.take_events.map { |_u,p| p['n'] })
session.participants.delete_if { |p| p.id==40 }
deliver.call(40,9)
assert_equal([],channel.take_events)
session.participants << ChannelParticipant.new(41,'Bob')
deliver.call(41,1)
deliver.call(40,9)
deliver.call(41,2)
assert_equal([1,2],channel.take_events.map { |_u,p| p['n'] })
channel.enable_events('power-empires-private-1',routing: :peers,membership_sequences:true)
sent_before=session.sent.length
assert(channel.send_event(pack.call(3),express:true))
now += 0.04
channel.tick
assert_equal(sent_before,session.sent.length,'Membership-scoped sequence lane must not emit or retry a fast event')
sends.finish; channel.tick
assert_equal(%w[Observer Bob],session.reliable_sent.last.last)
channel.enable_events('power-empires-private-1',routing: :peers,membership_sequences:false)
assert(channel.send_event(pack.call(4),only:'Bob',express:true))
now += 0.04
channel.tick
sends.finish; channel.tick
assert_equal(['Bob'],session.reliable_sent.last.last)
assert_equal(sent_before,session.sent.length,'An addressed event must never be broadcast as a fast copy')
channel.close
puts 'Realtime: addressed snapshots and events, vanished recipients and independent deliveries passed.'
