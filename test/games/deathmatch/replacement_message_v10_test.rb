require_relative '../../support/table_lifecycle_controls_2'
require_relative '../../support/localization'
$game_room_test_user = 'Alice'
broker = NativeLiveSessionsBroker.new
app = LifecycleApp.new(broker)
game = GameRoomGames::Deathmatch.new
table = app.lobby.create_table(name: 'Replacement message', game: game.id, owner: 'Alice',
  game_options: JSON.generate(game.default_options)).table
bob = GameRoomTransport.new(ProgramDouble.new(broker.endpoint('Bob')))
Thread.current[:game_room_test_user] = 'Bob'
bob.join_room(table, 'Bob')
Thread.current[:game_room_test_user] = 'Alice'
session = app.games.start_session(table: table, game: game.id, players: %w[Alice Bob], options: table['game_options'])
%w[en pl].each do |language|
  GameRoomTestLocalization.use_language(language)
  before = app.games.snapshot_for(session).events
  result = app.send(:change_table_control, table, :replace_player, 'Bob', replacement: nil)
  expected = language == 'pl' ? 'W Deathmatchu odejścia graczy są obsługiwane automatycznie.' : 'In Deathmatch, players who leave are handled automatically.'
  assert(result.nil? && app.notices.last == expected, "Wrong manual replacement refusal: #{app.notices.last}")
  assert(app.games.snapshot_for(session).events == before, 'Manual refusal wrote a control event')
end
puts 'PASS actual owner replace-with-computer path: localized automatic-departure refusal, no write'
