require_relative '../support/native_room_harness'
require_relative '../../games/four_in_a_row'

h = NativeRoomHarness.new(game: GameRoomGames::FourInARow.new, users: %w[Alice Bob])
drop = ->(player, column) { h.write(player, [GameRoomGames::EventCommand.new(action: 'drop', value: column.to_s)]) }
h.start
old = h.session.dup
7.times { |i| i.even? ? drop.call('Alice', 1) : drop.call('Bob', 2) }
assert_equal('Alice', h.replay('Alice').winner)
h.start
fresh = h.session.dup
assert(old['__id'] != fresh['__id'])
h.view('Alice').fail_next_push = :after
h.broker.automatic_delivery = false
begin
  drop.call('Alice', 3)
  raise 'Lost acknowledgement expected'
rescue EltenAPI::LiveSessions::TimeoutError
end
transport = h.transports.fetch('Alice')
assert(transport.pending_move_error(h.table['__id']))
h.as('Alice') { transport.reconcile(h.table['__id']) }
h.broker.deliver
repo = h.repositories.fetch('Alice')
assert_equal([], repo.consume_recovered_events(old))
events = h.replay('Bob').accepted_events
assert_equal(1, events.size)
assert_equal(events.map { |e| repo.event_id(e) }, repo.consume_recovered_events(fresh).map { |e| repo.event_id(e) })
assert_equal([], repo.consume_recovered_events(fresh))
puts 'PASS the rematch retains exactly one receipt for its committed move after the old screen checks'
