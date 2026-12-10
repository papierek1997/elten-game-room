require_relative '../support/native_room_harness'
require_relative '../support/server_clock'
require_relative '../../games/four_in_a_row'

# Count actual record payload inspections during play, not time spent filling
# or validating the test log. Each scenario runs in its own Ruby process.
counter = {active: false, reads: 0}
probe = Module.new do
  define_method(:packet) do
    counter[:reads] += 1 if counter[:active]
    super()
  end
end
GameRoomLiveSessionStore::Record.prepend(probe)
original_clock = GameRoomClock.clock
GameRoomClock.instance_variable_set(:@clock, game_room_test_clock { 3_000 })
begin
  h = NativeRoomHarness.new(game: GameRoomGames::FourInARow.new, users: %w[Alice Bob])
  owner = h.transports.fetch('Alice')
  room = h.table.fetch('__id')
  store = owner.instance_variable_get(:@live_store)
  assert(!owner.note_realtime_activity(room, 1), 'Waiting room accepted match activity')
  h.start
  first = h.session.fetch('__id')
  h.write('Alice', [GameRoomGames::EventCommand.new(action: 'drop', value: '1')])
  h.start
  current = h.session.fetch('__id')
  assert(first != current && !owner.note_realtime_activity(room, first), 'Earlier match counted after rematch')
  assert(owner.note_realtime_activity(room, current), 'Rematch could not publish activity')

  guest = h.view('Bob')
  chat = GameRoomEventProtocol.record_packet(kind: 'room_activity', actor: 'Bob',
    data: {'activity_kind' => 'chat', 'message' => 'hi', 'owner' => 'Alice', 'game' => h.game.id})
  counts, copies = {}, {}
  h.broker.automatic_delivery = false
  total = 0
  [32, 1024].each do |size|
    (size - total).times { guest.stack_push(chat, message_id: SecureRandom.uuid) }
    h.broker.deliver
    total = size
    rows = store.send(:records_for, room, read_only: true)
    assert_equal(size, rows.count { |record| record.packet.dig('data', 'message') == 'hi' })
    assert(owner.note_realtime_activity(room, current))
    source = store.send(:room_state, room).records
    originals_copied = 0
    copy = TracePoint.new(:c_call) do |call|
      originals_copied += source.length if call.method_id == :dup && call.self.equal?(source)
    end
    counter[:reads] = 0
    counter[:active] = true
    copy.enable { 12.times { assert(owner.note_realtime_activity(room, current)) } }
    counter[:active] = false
    counts[size] = counter[:reads]
    copies[size] = originals_copied
  end
  # A single incoming line invalidates even a warm viewport of the accepted
  # log. An optional hint is not allowed to perform the pending validation.
  guest.stack_push(chat, message_id: SecureRandom.uuid)
  h.broker.deliver
  counter[:reads] = 0
  counter[:active] = true
  assert(!owner.note_realtime_activity(room, current), 'Realtime activity authenticated a dirty history in the play frame')
  counter[:active] = false
  assert_equal(0, counter[:reads], 'Activity inspected log entries after a new chat line')
  store.send(:records_for, room, read_only: true)
  assert(owner.note_realtime_activity(room, current), 'Realtime activity did not resume when its usual reader caught up')
  puts "Authenticated payload reads for 12 warm rallies by chat length: #{counts.inspect}"
  puts "Raw history references copied for 12 warm rallies: #{copies.inspect}"
  assert(copies.values.all?(&:zero?), 'Warm realtime activity duplicated the complete raw log')
  assert(counts.fetch(1024) <= counts.fetch(32) + 2 && counts.fetch(1024) <= 48,
    'Realtime play searched the old conversation again on each rally')
ensure
  counter[:active] = false
  GameRoomClock.instance_variable_set(:@clock, original_clock)
end
puts 'PASS realtime activity: waiting room, rematch, constant warm work and no validation of a dirty history'
