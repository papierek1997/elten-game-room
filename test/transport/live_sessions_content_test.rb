require_relative '../support/native_room_harness'
require_relative '../../lib/game_session_content'

key = GameRoomSessionContent::OPTION_KEY
options = {'map' => 'custom:content-fixture', key => 'a' * GameRoomSessionContent::MAX_BYTES}
h = NativeRoomHarness.new(users: %w[Alice Bob], options: options)
assert(h.core.metadata.fetch(GameRoomSessionContent::METADATA_KEY)['payload'] == options[key], 'native metadata has no content')
assert(!JSON.generate(h.core.discovery_metadata).include?(options[key]), 'discovery exposed the content')
assert(h.core.metadata['protocol'] == GameRoomLiveSessionStore::CONTENT_DISCOVERY_PROTOCOL, 'custom table lost its content protocol')
assert(![GameRoomLiveSessionStore::CURRENT_DISCOVERY_PROTOCOL, GameRoomLiveSessionStore::SERVER_RANDOM_DISCOVERY_PROTOCOL,
  GameRoomLiveSessionStore::PRIVATE_CARDS_DISCOVERY_PROTOCOL].include?(h.core.metadata['protocol']),
  'the content protocol collides with an older protocol')
h.core.stack_entry_bytes = 1536
h.start
h.add_client('Late')
assert(h.join('Late'), 'late client cannot join')
%w[Alice Bob Late].each do |user|
  session = h.repositories[user].snapshot_for(h.session).session
  assert(JSON.parse(session['options']) == options, "#{user} did not receive complete session options")
  table = h.transports[user].room_snapshot(h.table)[:table]
  assert(JSON.parse(table['game_options']) == options, "#{user} did not receive complete table options")
end
assert(h.core.entries.all? { |entry| JSON.generate(entry['packet']).bytesize <= 1536 }, 'map was placed in a stack record')
assert(h.core.entries.none? { |entry| JSON.generate(entry['packet']).include?(options[key]) }, 'stack contains map bytes')

h.as('Bob') { h.transports['Bob'].deactivate_table(table_id: h.table['__id']) }
assert(h.join('Bob'), 'reconnect failed')
assert(JSON.parse(h.repositories['Bob'].snapshot_for(h.session).session['options']) == options, 'reconnect lost map')
h.start
assert(JSON.parse(h.repositories['Bob'].snapshot_for(h.session).session['options']) == options, 'rematch trimming lost map')

h.view('Alice').transfer_ownership(h.view('Alice').participants.find { |person| person.user == 'Bob' })
assert(JSON.parse(h.repositories['Bob'].snapshot_for(h.session).session['options']) == options, 'host transfer lost map')
assert(h.core.discovery_metadata['protocol'] == GameRoomLiveSessionStore::CONTENT_DISCOVERY_PROTOCOL, 'content protocol was downgraded')

original = NativeRoomHarness.new(users: %w[Original Guest], options: {'map' => 'rtr_arena'})
assert(!original.core.metadata.key?(GameRoomSessionContent::METADATA_KEY), 'original table got new content metadata')
assert(original.core.metadata['protocol'] == GameRoomLiveSessionStore::CURRENT_DISCOVERY_PROTOCOL, 'original protocol changed')
original.start
assert(JSON.parse(original.session['options']) == {'map' => 'rtr_arena'}, 'original options changed')
puts 'PASS live content projection: bounded references, native metadata, late join, reconnect, rematch, original protocol'
