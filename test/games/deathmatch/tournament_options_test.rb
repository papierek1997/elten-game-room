require_relative '../../support/deathmatch/access_program'
require_relative '../../support/assertions'
require_relative '../../../developer/entry'
require_relative '../../../lib/tournaments/publication'
require_relative '../../support/deathmatch/custom_maps'
extend GameRoomTest::Assertions

game = GameRoomGames::Deathmatch.new
program = AccessProgram.new
AccessProgram.deathmatch_progression_app = nil
options = game.default_options
test_options = game.prepare_tournament_options(program,options)
assert_equal(test_options, game.new_game_options(test_options), 'Starting a tournament changed its bound options')
key = GameRoomDeathmatch::TestMatch::KEY
assert(test_options.key?(key),'XP-inaccessible tournament was not marked as a test')
AccessProgram.deathmatch_progression_app = '11111111-1111-1111-1111-111111111111'
normal = game.prepare_tournament_options(program,options)
assert_equal(normal, game.new_game_options(normal))
assert(!normal.key?(key),'Available tournament was marked as a test')
assert_equal(test_options,game.prepare_tournament_options(program,options,existing:test_options))
assert_equal(normal,game.prepare_tournament_options(program,test_options,existing:normal))
program.failure = EltenLink::Error.new(code:'apps.tables.stamp_required')
assert_equal(nil,game.prepare_tournament_options(program,normal,existing:normal))
assert_equal(test_options,game.prepare_tournament_options(program,options,existing:test_options))
program.failure = EltenLink::Error.timeout
assert_equal(nil,game.prepare_tournament_options(program,options))
assert_equal(nil,game.prepare_tournament_options(program,options.merge('frag_limit'=>0)))
assert(program.alerts.last.include?('frag limit'))
program.failure = nil

publish = ->(value) do
  GameRoomTournaments::Publication.from_draft(draft:{'name'=>'DM','game_id'=>'deathmatch','game_options'=>value,
    'format'=>'round_robin','rematch'=>false,'players_per_match'=>2,'pairing'=>'all_combinations','windows'=>[],
    'starts_at'=>0,'deadline_at'=>0},
    registry:GameRoomGames::CATALOG,publication_key:'dm-fixture',rules:'Rules',registration_opens_at:100,
    registration_closes_at:0,timezone:'UTC')
end
[options,test_options].each { |value| assert(publish.call(value)) }
[options.merge(key=>{}),options.merge('unknown'=>1),options.merge('frag_limit'=>0)].each do |value|
  assert_raises(GameRoomTournaments::Publication::Invalid) { publish.call(value) }
end
entry = GameRoomDeathmatch::CustomMaps.build(CustomMapFixture.document.serialize)
custom = game.normalize_options(options.merge('map'=>entry.id,GameRoomSessionContent::OPTION_KEY=>entry.payload))
published = publish.call(custom)
assert_equal(custom,JSON.parse(published.to_row['settings_json'])['game_options'])
bad = custom.merge(GameRoomSessionContent::OPTION_KEY=>'broken')
assert_raises(GameRoomTournaments::Publication::Invalid) { publish.call(bad) }
puts 'PASS Deathmatch tournament setup: access-based immutable XP mode, explicit failure, finite matches, strict extensions and self-contained custom maps'
