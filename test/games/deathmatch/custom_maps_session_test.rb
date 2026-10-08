require 'tmpdir'
require_relative '../../support/deathmatch_session'
require_relative '../../support/deathmatch/custom_maps'
require_relative '../../support/deathmatch_match_log'
require_relative '../../../lib/deathmatch/map_editor/storage'
require_relative '../../../lib/table_variant'

Dir.mktmpdir('custom-map-session-', ENV['TMPDIR']) do |root|
  creator = Struct.new(:data_path).new(root)
  storage = GameRoomDeathmatch::MapEditor::Storage.new(creator)
  document = CustomMapFixture.document
  path = storage.save(document)
  entry = GameRoomDeathmatch::CustomMaps.build(document.serialize)
  editor = GameRoomGames::Deathmatch.new.option_editor_game(program: creator, creating_table: true)
  options = editor.normalize_options('map' => entry.id, 'frag_limit' => 0, 'deathmatch_professions' => 0)
  h = DeathmatchSessionTest::Harness.new(options: options)
  begin
    h.room.core.stack_entry_bytes = 1536
    h.room.add_client('Visitor')
    discovered = h.room.transports['Visitor'].discover_rooms.find { |table| table['__id'] == h.room.table['__id'] }
    assert(discovered, 'non-member did not discover the custom table')
    public_options = JSON.parse(discovered.fetch('game_options'))
    assert(!public_options.key?(GameRoomSessionContent::OPTION_KEY), 'discovery exposed the map content')
    announcement = h.game.table_options_announcement(public_options)
    assert(announcement.include?('Map: Custom map'), "wrong lobby map announcement: #{announcement}")
    notice = GameRoomTableVariant.text(h.game, GameRoomTableVariant.payload(h.game, public_options))
    assert(notice.include?('Custom map'), "wrong table-watch map text: #{notice}")
    [announcement, notice].each do |text|
      assert(!text.match?(/Unavailable|my map|recommended for/), "discovery invents unavailable map details: #{text}")
    end
    assert(h.game.validation_error(public_options).include?('missing, damaged'), 'unhydrated discovery map has the wrong validation error')
    puts "PASS non-member discovery Ctrl+R: #{announcement}"
    puts "PASS non-member table-watch notification: #{notice}"
    File.unlink(path)
    h.advance(100)
    host, guest = h.clients.values_at('Alice', 'Bob')
    expected = CustomMapFixture.geometry(GameRoomDeathmatch::CustomMaps.resolve(options))
    [host, guest].each do |client|
      assert(CustomMapFixture.geometry(client.instance_variable_get(:@map)) == expected, 'received geometry differs')
    end
    assert(!host.instance_variable_get(:@map).equal?(guest.instance_variable_get(:@map)), 'clients share a map')
    guest_options = JSON.parse(h.room.repositories['Bob'].snapshot_for(h.room.session).session['options'])
    guest_announcement = h.game.table_options_announcement(guest_options)
    assert(guest_announcement.include?('Map: Custom arena (custom map), recommended for 2 players'),
      "wrong guest Ctrl+R map announcement: #{guest_announcement}")
    puts "PASS joined guest Ctrl+R: #{guest_announcement}"
    host.engine.players[1].x, host.engine.players[1].y, host.engine.players[1].angle = 4, 4, 0
    h.advance(4)
    before = host.engine.players[1].y
    h.surfaces['Bob'].controls[:forward] = 1
    h.advance(6)
    h.surfaces['Bob'].controls[:forward] = 0
    assert(host.engine.players[1].y > before, 'guest movement did not reach host through EventChannel')
    cached = guest.instance_variable_get(:@map)
    h.refresh
    assert(guest.instance_variable_get(:@map).equal?(cached), 'presentation reconstructed the map')
    h.enter('Late')
    h.surfaces['Late'].on_deathmatch_command.call('join')
    h.advance(150)
    assert(h.room.replay('Late').players.include?('Late'), 'late dm_join was not accepted')
    assert(CustomMapFixture.geometry(h.clients['Late'].instance_variable_get(:@map)) == expected, 'late client lost map')
    h.room.assert_converged('custom map late join')
    log_storage = DeathmatchMatchLogTest::Storage.new
    recorder = DeathmatchMatchLogTest.recorder(log_storage)
    replay = h.room.replay('Bob')
    recorder.observe(replay, owner: 'Alice', host: false)
    recorder.close
    saved = JSON.parse(JSON.generate(log_storage.last))
    assert(CustomMapFixture.geometry(GameRoomDeathmatch::CustomMaps.resolve(saved.fetch('header').fetch('options'))) == expected,
      'match log needs the deleted local map')
    assert(!h.game.supports_saved_games?, 'saved-game support changed')
    assert(h.room.core.entries.all? { |row| JSON.generate(row['packet']).bytesize <= 1536 }, 'production stack envelope exceeds native limit')
    puts 'PASS custom map: LiveSessions and EventChannel pair, guest movement, late dm_join, independent geometry and match log after file removal'
  ensure
    h.close
  end
end
