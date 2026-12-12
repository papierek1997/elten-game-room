require_relative '../support/invitation_fresh_endpoint'

# The initial lookup is valid. Only the time spent in the question about
# leaving one's current table (or obtaining the final receipt list) changes.
now = Time.now.to_i
GameRoomClock.define_singleton_method(:now) { now }
issues = []
[:deadline, :revoked, :error, :pending, :valid].each do |phase|
  InvitationRepository::SENT_LOCK.synchronize { InvitationRepository::SENT.clear }
  broker, gateway = NativeLiveSessionsBroker.new, DurableNoticeGateway.new
  owner, guest = %w[Owner Guest].map { |name| InvitationAppDriver.new(broker, name, gateway) }
  $game_room_test_user = 'Owner'
  target = owner.transport.create_room(name: 'New', game: 'uno', owner: 'Owner', game_options: '{}')
  owner.send(:deliver_table_invitation, target, 'Guest')
  $game_room_test_user = 'Guest'
  previous = guest.transport.create_room(name: 'Old', game: 'uno', owner: 'Guest', game_options: '{}')
  notification = gateway.rows['Guest'].first
  invitation = guest.send(:load_pending_invitations).first.fetch(:invitation)
  calls = []
  guest.define_singleton_method(:confirm) do |_|
    calls << :confirm
    now = invitation.expires_at if phase == :deadline
    notification.revoked = true if phase == :revoked
    gateway.error = EltenAPI::LiveSessions::TimeoutError.new('offline') if phase == :error
    true
  end
  guest.define_singleton_method(:pending_invitations_for_table) do |row|
    result = super(row)
    now = invitation.expires_at if phase == :pending
    result
  end
  guest.define_singleton_method(:establish_invited_table_transport) do |row, &block|
    calls << :establish
    super(row, &block)
  end
  result = guest.send(:accept_pending_invitation, invitation)
  old_open = !broker.cores.fetch(previous['__live_session_id']).closed
  if phase == :valid
    assert(result && !old_open && calls == [:confirm, :establish], "Valid switch was blocked: #{calls.inspect}")
  else
    issues << phase unless !result && old_open && calls == [:confirm] &&
      broker.cores.fetch(target['__live_session_id']).participants.keys == ['owner'] &&
      (phase == :error ? !guest.errors.empty? : guest.alerts.last.to_s.include?('invitation'))
  end
end
assert(issues.empty?, "Left current room or lost explanation on late failure: #{issues.inspect}")
puts 'PASS invitation expires, is withdrawn or cannot be verified during switch; control joins'
