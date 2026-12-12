require_relative '../support/invitation_fresh_endpoint'

def invitation_switch
  InvitationRepository::SENT_LOCK.synchronize { InvitationRepository::SENT.clear }
  broker, gateway = NativeLiveSessionsBroker.new, DurableNoticeGateway.new
  alice, bob = %w[Alice Bob].map { |user| InvitationAppDriver.new(broker, user, gateway) }
  $game_room_test_user = 'Alice'
  table = alice.transport.create_room(name: 'New visit', game: 'uno', owner: 'Alice', game_options: '{}')
  assert(alice.send(:deliver_table_invitation, table, 'Bob').created?, 'Invitation was not offered')
  $game_room_test_user = 'Bob'
  invitation = bob.send(:load_pending_invitations).first.fetch(:invitation)
  yield bob, invitation
end

failures = []
[:existing, :replacement, :provisional].product([:invited, :manual]).each do |visit, mode|
  invitation_switch do |app, invitation|
    transport, target = app.transport, invitation.table
    if visit == :existing
      assert(transport.join_room(target, 'Bob') == :joined, 'Setup could not join')
    end
    retained = nil
    stop = lambda do
      if visit == :replacement
        assert(transport.deactivate_table(table_id: target), 'Cannot leave first visit')
        assert(transport.join_room(target, 'Bob') == :joined, 'Cannot rejoin')
      end
      retained = transport.membership_token(target)
      nil
    end
    if mode == :invited
      app.define_singleton_method(:leave_current_table) { |_row| stop.call }
      begin
        app.send(:invitation_acceptance).join(invitation, current: {'__id' => 999})
        raise 'Failed departure was accepted'
      rescue GameRoomNetworkErrors::GamePaused
        # The switch did not complete.
      end
    else
      lobby = app.instance_variable_get(:@lobby)
      lobby.define_singleton_method(:join_table) do |row, _user, **_options|
        stop.call
        LobbyRepository::JoinResult.new(table: row, status: :closed, members: [])
      end
      snapshot = LobbyRepository::TableSnapshot.new(table: target, members: ['Alice'], bots: [])
      result = app.send(:join_table_snapshot, snapshot)
      assert(!result.respond_to?(:entered?) || !result.entered?, 'Rejected join was accepted')
    end
    assert(retained, "Failure hook did not run: #{mode} #{visit} #{app.errors.inspect}")
    wanted = visit == :provisional ? nil : retained
    failures << [mode, visit] unless transport.membership_token(target).equal?(wanted)
    failures << [mode, visit, :marker] if transport.consume_new_join(target['__id'], 'Bob')
  end
end
assert(failures.empty?, "Incorrect visit rollback or stale admission mark: #{failures.inspect}")
puts 'PASS exact guest rollback on invitation switch and manual join'
