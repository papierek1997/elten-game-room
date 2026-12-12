require_relative '../support/native_room_harness'

# A successful join must not require the optional announcement to be
# delivered. A timeout *before* storage or a full room history leaves no
# authoritative joined row, including when a previous visit did have one.
leaks = []
[:before, :after, EltenAPI::LiveSessions::StackFull.new('full')].each do |fault|
  h = NativeRoomHarness.new(users: ['Alice'])
  h.add_client('Bob')
  owner, guest = h.transports.values_at('Alice', 'Bob')
  chat = lambda do |text|
    h.as('Alice') do
      TableActivityRepository.new(server_tables: {}, transport: owner).append(
        table: h.table, kind: 'chat', actor: 'Alice', message: text)
    end
  end
  repository = -> { TableActivityRepository.new(server_tables: {}, transport: guest) }
  lobby = LobbyRepository.new(ProgramDouble.new(h.broker.endpoint('Bob')), transport: guest,
    activity_repository: repository.call, server_tables: {})
  2.times do |index|
    hidden = chat.call("Before arrival #{index}")
    assert(h.join('Bob'), 'Unable to attach a fresh visitor')
    h.view('Bob').fail_next_push = fault
    result = h.as('Bob') { lobby.join_table(h.table, 'Bob') }
    assert(result.entered?, 'A failed announcement rejected the visit')
    after = chat.call("After arrival #{index}")
    cold = repository.call
    rows = h.as('Bob') { cold.entries_for(result.table, viewer: 'bOB') }
    leaks << [fault.to_s, index] if rows.any? { |row| row.id <= hidden.id }
    assert(rows.last&.id == after.id, 'Current chat disappeared with a missing visit marker')
    assert(h.as('Bob') { cold.entries_for(result.table, viewer: 'Bob', limit: 1) }.map(&:id) == [after.id],
      'A short history window discarded a visible chat entry')
    assert(h.as('Bob') { cold.entries_for(result.table) }.any? { |row| row.id == hidden.id },
      'A scoped read must not trim the original log')
    # Another reader can attach to the same SDK visit after a widget join.
    h.as('Bob') do
      alternate = GameRoomTransport.new(ProgramDouble.new(h.broker.endpoint('Bob')))
      alternate.start
      alternate_rows = TableActivityRepository.new(server_tables: {}, transport: alternate)
        .entries_for(result.table, viewer: 'Bob')
      assert(alternate_rows.map(&:id) == rows.map(&:id), 'Second transport changed the visit boundary')
    end
    if index.zero?
      h.as('Bob') do
        cold.append(table: result.table, kind: 'joined', actor: 'Bob') unless fault == :after
        guest.deactivate_table(table_id: h.table['__id'])
      end
    end
  end
end
assert(leaks.empty?, "History from before the visit visible: #{leaks.inspect}")
puts 'PASS missing or lost joined ACK: chat boundaries for the first visit and a later rejoin'
