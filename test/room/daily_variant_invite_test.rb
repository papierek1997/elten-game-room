require_relative '../support/invitation_fresh_endpoint'

broker, gateway = NativeLiveSessionsBroker.new, DurableNoticeGateway.new
owner, guest = %w[Alice Guest].map { |name| InvitationAppDriver.new(broker, name, gateway) }
game = GameRoomGames::Krowa.new
$game_room_test_user = 'Guest'
previous = guest.transport.create_room(name: 'Current', game: 'uno', owner: 'Guest', game_options: '{}')
$game_room_test_user = 'Alice'
table = owner.transport.create_room(name: 'Change', game: game.id, owner: 'Alice', private_table: true,
  game_options: JSON.generate(game.table_creation_options('variant'=>'random')))
assert(owner.send(:deliver_table_invitation, table, 'Guest').created?, 'Original grant not issued')
$game_room_test_user = 'Guest'
invitation = guest.send(:load_pending_invitations).first.fetch(:invitation)
confirmed = false
guest.define_singleton_method(:confirm) do |_|
  $game_room_test_user = 'Alice'
  owner.transport.update_room(table, {'game_options'=>JSON.generate(game.table_creation_options('variant'=>'daily'))}, actor: 'Alice')
  confirmed = true
  $game_room_test_user = 'Guest'
  true
end
result = guest.send(:accept_pending_invitation, invitation)
assert(confirmed && !result && !guest.transport.membership_token(table) &&
  guest.transport.membership_token(previous) && guest.alerts.last.to_s.include?('Daily Krowa'),
  "Variant changed during confirmation: #{[confirmed, !!result, guest.alerts, guest.errors].inspect}")
puts 'PASS an invitation to a different variant cannot displace the current visit'
