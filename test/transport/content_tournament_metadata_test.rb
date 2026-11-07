require_relative '../support/native_room_harness'
require_relative '../../lib/game_session_content'
require_relative '../../games/uno'

marker = {'publication_ref' => {'author' => 'alice', 'publication_key' => 'fixture'},
  'schedule_id' => 'a' * 64, 'match_id' => 'b' * 64, 'leg' => 1}
options = {'map' => 'custom:fixture', GameRoomSessionContent::OPTION_KEY => 'x' * GameRoomSessionContent::MAX_BYTES}
h = NativeRoomHarness.new(users: %w[Alice Bob], options: options, tournament: marker)
begin
  assert_equal(marker, h.core.metadata['tournament_match'])
  assert_equal(marker, GameRoomTournamentMarker.unpack(h.core.discovery_metadata['match_ref']))
  assert(!h.core.discovery_metadata.key?(GameRoomSessionContent::METADATA_KEY), 'Discovery exposed map content')
  h.core.stack_entry_bytes = 1536
  h.start
  %w[Alice Bob].each do |user|
    snapshot = h.repositories[user].snapshot_for(h.session)
    assert_equal(options, JSON.parse(snapshot.session['options']))
    assert_equal(marker, h.transports[user].room_snapshot(h.table)[:table]['tournament_match'])
  end
  assert(h.core.entries.all? { |entry| JSON.generate(entry['packet']).bytesize <= 1536 },
    'Combining a content reference with a tournament marker expanded stack records')

  # Leave room for the custom map alone, but not the tournament marker.
  # Rejection must happen before creating a native room.
  maximum = JSON.generate(h.core.metadata.reject { |key, _| key == 'tournament_match' }).bytesize
  broker = NativeLiveSessionsBroker.new
  endpoint = broker.endpoint('Alice')
  endpoint.define_singleton_method(:limits) { {'max_metadata_bytes' => maximum} }
  transport = GameRoomTransport.new(ProgramDouble.new(endpoint))
  assert_raises(GameRoomSessionContent::Error) do
    h.as('Alice') do
      transport.create_room(name: 'Native test room', game: 'test', owner: 'Alice',
        game_options: JSON.generate(options), tournament_match: marker)
    end
  end
  assert(broker.cores.empty?, 'Oversize combined metadata created a native table')
  [marker, nil].each do |tournament|
    error = assert_raises(GameRoomSessionContent::Error) do
      h.as('Alice') do
        transport.create_room(name: 'Native test room', game: 'uno', owner: 'Alice',
          game_options: JSON.generate(options), tournament_match: tournament)
      end
    end
    assert(error.message.include?('cannot replace a required game protocol'), 'Wrong failure for incompatible table content')
    assert(broker.cores.empty?, 'Table content downgraded the private-card or server-random protocol')
  end
  puts 'PASS content + tournament metadata: both identities preserved, bounded discovery/stack, pre-create limit'
ensure
  h.as('Alice') { h.view('Alice')&.close }
end
