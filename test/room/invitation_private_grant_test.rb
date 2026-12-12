require_relative '../support/invitation_fresh_endpoint'

def invitation_grant
  InvitationRepository::SENT_LOCK.synchronize { InvitationRepository::SENT.clear }
  broker, gateway = NativeLiveSessionsBroker.new, DurableNoticeGateway.new
  owner, guest, second = %w[Alice Guest Bob].map { |name| InvitationAppDriver.new(broker, name, gateway) }
  $game_room_test_user = 'Alice'
  table = owner.transport.create_room(name: 'Separate grants', game: 'uno', owner: 'Alice', game_options: '{}', private_table: true)
  assert(owner.send(:deliver_table_invitation, table, 'Guest').created?, 'Original grant not issued')
  assert(owner.send(:deliver_table_invitation, table, 'Bob').created?, 'Second visitor was not invited')
  $game_room_test_user = 'Bob'
  assert(second.transport.join_room(table, 'Bob') == :joined, 'Could not join with second sender')
  $game_room_test_user = 'Guest'
  first = guest.send(:load_pending_invitations).first.fetch(:invitation)
  yield table, owner, guest, second, first, broker, gateway
end

failures = []
[:same, :different, :unbound].product([:accept, :reject, :fresh]).each do |who, action|
  invitation_grant do |table, owner, guest, second, first, broker, gateway|
    gateway.rows['Guest'].first.metadata.delete_if { |key, _| key.start_with?('native_invitation_') } if who == :unbound
    $game_room_test_user = who == :different ? 'Bob' : 'Alice'
    sender = who == :different ? second : owner
    InvitationRepository.resolve_sent(first)
    assert(sender.send(:deliver_table_invitation, table, 'Guest').created?, 'Replacement was not sent')
    $game_room_test_user = 'Guest'
    guest = InvitationAppDriver.new(broker, 'Guest', gateway, fresh: true) if action == :fresh
    old_action = action == :accept ? :accept_pending_invitation : :reject_pending_invitation
    old = guest.send(old_action, first)
    current = guest.send(:load_pending_invitations).map { |choice| choice[:invitation] }
    replacement = gateway.rows['Guest'].last
    valid = current.size == 1 && current.first.id == replacement.metadata['invitation_id'] &&
      current.first.sender == replacement.sender && !replacement.revoked
    failures << [who, action] unless !old && valid && guest.send(:accept_pending_invitation, current.first)
  end
end
assert(failures.empty?, "Old notification used a different private grant: #{failures.inspect}")
invitation_grant do |_table, _owner, _guest, _second, first, broker, gateway|
  notice = gateway.rows['Guest'].first
  notice.metadata.delete_if { |key, _| key.start_with?('native_invitation_') }
  guest = InvitationAppDriver.new(broker, 'Guest', gateway, fresh: true)
  assert(guest.send(:load_pending_invitations).one?, 'An unambiguous notice was hidden')
  gateway.send('Guest', notice.metadata.merge('invitation_id' => first.id + 1), sender: 'Alice')
  assert(guest.send(:load_pending_invitations).empty?, 'Unbound notices were guessed by list position')
  notice.metadata['native_expires_at'] += 10
  current = guest.send(:load_pending_invitations)
  assert(current.one? && current.first[:invitation].id != first.id, 'Grant expiration did not disambiguate notices')
end
invitation_grant do |table, _owner, guest, second, first, _broker, _gateway|
  # A newer grant arrives between discovery and the SDK refresh immediately
  # before joining. The original visitor must not consume this one either.
  grant = first.table.fetch('__discovered_session')
  grant.define_singleton_method(:refresh) do |**options|
    $game_room_test_user = 'Bob'
    assert(second.send(:deliver_table_invitation, table, 'Guest').created?, 'Replacement not issued at refresh')
    $game_room_test_user = 'Guest'
    super(**options)
  end
  assert(guest.transport.join_room(first.table, 'Guest') == :closed, 'A late grant was accepted at refresh')
  assert(!guest.transport.membership_token(table), 'An unauthorized membership was opened')
end
invitation_grant do |table, owner, _guest, _second, first, _broker, _gateway|
  item = first.table.fetch('__discovered_session')
  data = item.invitation.merge('generation' => true)
  item.define_singleton_method(:invitation) { data }
  assert(!GameRoomInvitationIdentity.current_grant?(first.invitation, first.table), 'Invalid grant treated as consumed')
  $game_room_test_user = 'Alice'
  [true, {'expires_at' => []}].each do |invalid|
    owner.transport.define_singleton_method(:invite_user) { |**| {'invitation' => invalid} }
    begin
      owner.send(:deliver_table_invitation, table, 'NewGuest')
      raise 'Sent an invitation with a malformed grant'
    rescue GameRoomNetworkErrors::UnsupportedInvitation
    end
  end
end
puts 'PASS single private grant across durable notifications and the native queue'
