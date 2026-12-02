require_relative '../support/native_room_harness'
require_relative '../../games/farkle'

# The background departure worker and the table runner can both notice the
# same handoff before either gets the room's write lock. Run their operations
# in that order without relying on the OS thread scheduler or a dice roll.
h = NativeRoomHarness.new(game: GameRoomGames::Farkle.new, users: %w[Alice Bob Carol])
h.start
id = h.table.fetch('__id')
sid = h.session.fetch('__id')
bob = h.transports.fetch('Bob')
store = bob.instance_variable_get(:@live_store)
original = store.method(:publish_control)
interleave = true
replacement = nil
store.define_singleton_method(:publish_control) do |*args, **kwargs|
  if interleave
    interleave = false
    reconcile_control_owner(id)
    bob.replace_game_player(id, session_id: sid, player: 'Alice')
    replacement = h.repositories.fetch('Bob').session_for_table(h.table).fetch('__players').first
  end
  original.call(*args, **kwargs)
end
h.as('Alice') { h.transports.fetch('Alice').transfer_room_owner(h.table, 'Bob') }
h.as('Bob') { store.reconcile_control_owner(id) }
assert(GameRoomParticipants.bot?(replacement), 'The interleaved substitution did not take place')
session = h.repositories.fetch('Carol').session_for_table(h.table)
assert_equal([replacement, 'Bob', 'Carol'], session.fetch('__players'), 'A delayed handoff restored the previous roster')
assert_equal(1, session.fetch('__seat_changes').size)
assert_equal(2, store.send(:control_ledger,id).records.size, 'Expected exactly one handoff and one substitution')
puts 'Concurrent handoff checks preserve the committed substitute and do not write twice.'
