require_relative '../../support/cash_auction'
require_relative '../../../lib/saved_game_archive'
include GameRoomTest::Assertions

game = GameRoomGames::CashAuction.new
match = CashAuctionFixture::Match.new(players: %w[Alice Bob], options: {'content_language_id'=>'en'}, rules_version: 6)
match.begin_round
match.bid('Bob', 100)
match.close_auction
match.reveal_question
original = match.replay
archive = GameRoomSavedGameArchive.new(nil, owner:'Alice')
archive.define_singleton_method(:persist) { |row| row }
table = {'owner'=>'Alice', 'name'=>'Quiz auction', 'private'=>true}
snapshot = Struct.new(:session, :events).new(match.session, match.events)
row = archive.put(game:game, table:table, snapshot:snapshot, repository:match.repository, now:match.now)
assert_equal(original.accepted_events.size, row.fetch('events').size)
assert(row['events'].none? { |event| event.key?('__server_random') || event.key?('__archive_replay') }, 'The save file contains projection metadata')
data = archive.restored_data(row, game:game, table_id:222, now:match.now+99)
restored_session = match.session.merge('__players'=>data[:players])
projected = data[:events].map { |event| GameRoomSessionClock.archived_event(event) }
restored = game.build_session_game.replay(restored_session, projected, match.repository)
assert_equal(original.state.values_at(:phase,:cash,:question,:pot), restored.state.values_at(:phase,:cash,:question,:pot))
assert_equal(original.history.map(&:text), restored.history.map(&:text))
plain = game.build_session_game.replay(restored_session, row['events'], match.repository)
assert_equal(0, plain.accepted_events.size, 'A value without a native draw was accepted as a fresh live event')
bad = projected.map(&:dup)
bad.first['value'] = '1|not-a-seed'
assert_equal(0, game.build_session_game.replay(restored_session, bad, match.repository).accepted_events.size,
  'An invalid archived draw bypassed the ordinary seed grammar')
puts 'PASS Cash Auction ordinary save and restored public draw; no native proof in the file, current moves and archived value validation still enforced'
