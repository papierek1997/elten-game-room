require_relative '../support/native_room_harness'

errors = []
[0, 1].each do |original_count|
  h = NativeRoomHarness.new(users: %w[Alice Bob], bots: original_count)
  h.start
  owner, guest = h.transports.values_at('Alice', 'Bob')
  lobby = LobbyRepository.new(nil, transport: owner)
  h.as('Alice') do
    assert(owner.abort_game(h.session), 'Abort not accepted')
    result = original_count.zero? ? lobby.add_bot(h.table) : lobby.remove_bot(h.table)
    assert(result.updated?, 'Could not change waiting bots')
    expected = lobby.snapshot_for(h.table).bots
    assert(expected.length == 1 - original_count, 'Fixture did not change count')
    stale = h.table.dup
    owner.transfer_room_owner(h.table, 'Bob')
    assert(lobby.add_bot(stale, snapshot: lobby.snapshot_for(h.table, force: true)).status == :stale,
      'Old owner could still edit after handoff')
    h.as('Bob') do
      current = guest.room_snapshot(h.table, force: true)
      errors << [original_count, expected, current[:bots]] unless current[:bots] == expected
      new_lobby = LobbyRepository.new(nil, transport: guest)
      action = expected.empty? ? :add_bot : :remove_bot
      assert(new_lobby.public_send(action, stale, snapshot: new_lobby.snapshot_for(h.table)).updated?,
        'Stale displayed row overruled the verified current owner')
    end
  end
end

h = NativeRoomHarness.new(users: %w[Alice Bob Carol], bots: 5)
h.start
h.as('Alice') do
  owner = h.transports.fetch('Alice')
  lobby = LobbyRepository.new(nil, transport: owner)
  %w[Bob Carol].each do |human|
    assert(owner.replace_game_player(h.table, session_id: h.session['__id'], player: human, replacement: nil), 'Cannot replace')
  end
  assert(owner.abort_game(h.session), 'Abort not accepted')
  assert(lobby.snapshot_for(h.table).bots.size == 7, 'Expected seven computers')
  assert(lobby.add_bot(h.table).status == :full, 'Admitted more computers while full')
  [6, 5].each do |expected|
    result = lobby.remove_bot(h.table)
    errors << [expected, result.status] unless result.updated? && lobby.snapshot_for(h.table).bots.size == expected
  end
end
assert(errors.empty?, "Waiting room reverted or trapped computers: #{errors.inspect}")
puts 'PASS waiting room computers survive handoff; excess computers can be removed'
