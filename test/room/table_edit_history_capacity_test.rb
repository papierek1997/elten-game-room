require_relative '../support/table_lifecycle_controls_2'
$game_room_test_user = 'Alice'
game = GameRoomGames::Domino.new
long = game.table_creation_options('score_limit'=>5000)
[4096, 32_768].each do |capacity|
  app = LifecycleApp.new(NativeLiveSessionsBroker.new)
  table = app.lobby.create_table(name: 'Room', game: game.id, owner: 'Alice',
    game_options: JSON.generate(game.table_creation_options), history_capacity: capacity).table
  app.form_answer = long
  ok = app.send(:change_table_game_options, table)
  saved = JSON.parse(app.lobby.snapshot_for(table, force: true).table['game_options'])
  if capacity < game.session_history_capacity(long)
    assert(!ok && saved != long && app.notices.one?, 'Long target saved without reserving the required history')
  else
    assert(ok && saved == long, 'Rejected a sufficient existing grant')
  end
end
puts 'PASS settings use actual native history budget'
