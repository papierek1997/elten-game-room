require_relative '../support/native_room_harness'

# A local failure during admission is not a request to close a table for
# everybody. A promotion between snapshot and leave must not be one either.
failures = []
%i[provisional departure returned_control new_guest].each do |edge|
  h = NativeRoomHarness.new(users: edge == :new_guest ? %w[Alice] : %w[Alice Carol])
  h.add_client('Bob')
  table = h.table
  core = h.broker.cores.fetch(table.fetch('__live_session_id'))
  user = %i[returned_control new_guest].include?(edge) ? 'Alice' : 'Bob'
  transport = h.transports.fetch(user)
  lobby = LobbyRepository.new(ProgramDouble.new(h.broker.endpoint(user)), transport: transport, server_tables: {})
  if edge == :provisional
    h.as('Bob') do
      row = transport.discover_rooms.find { |item| item['__id'] == table['__id'] }
      begin
        transport.establish_membership_status(table_id: row['__id'], owner: 'Alice', capacity: 8, user: 'Bob', table: row) do
          h.view('Alice').transfer_ownership(core.participants.fetch('bob'))
          raise IOError, 'admission interrupted'
        end
        raise 'Missing admission failure'
      rescue IOError => error
        raise unless error.message == 'admission interrupted'
      end
    end
  else
    assert(h.join('Bob')) unless edge == :new_guest
    original = transport.method(:deactivate_table)
    called = false
    transport.define_singleton_method(:deactivate_table) do |**options|
      called = true
      case edge
      when :new_guest then assert(h.join('Bob'))
      when :departure then h.view('Alice').transfer_ownership(core.participants.fetch('bob'))
      when :returned_control then h.view('Carol').transfer_ownership(core.participants.fetch('alice'))
      end
      original.call(**options)
    end
    departed = h.as(user) { lobby.leave_table(table, user) }
    assert(called, 'Departure boundary not reached')
  end
  failures << edge if core.closed || !h.view(user) || h.view(user).closed? ||
    !h.view(user).owner? || departed || core.participants.size < 2
end
assert(failures.empty?, "A deferred departure closed the wrong table: #{failures.inspect}")
puts 'PASS membership rollback and normal departure cannot close a table after a role change'
