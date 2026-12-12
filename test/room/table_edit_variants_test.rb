require_relative '../support/table_lifecycle_controls_2'

$game_room_test_user = 'Alice'
errors = []
[[GameRoomGames::Billiards.new, {'discipline'=>'friendly', 'rounds'=>2}],
 [GameRoomGames::Billiards.new, {'discipline'=>'cutthroat'}],
 [GameRoomGames::Krowa.new, {'variant'=>'race'}],
 [GameRoomGames::Roulette.new, {'mode'=>'social'}],
 [GameRoomGames::Mahjong.new, {'variant'=>'riichi'}]].each do |game, variant|
  app = LifecycleApp.new(NativeLiveSessionsBroker.new)
  options = game.table_creation_options(variant)
  table = app.lobby.create_table(name: 'Waiting', game: game.id, owner: 'Alice', private_table: true,
    game_options: JSON.generate(game.table_creation_options), history_capacity: game.session_history_capacity(options)).table
  app.form_answer = options
  saved = app.send(:change_table_game_options, table)
  current = JSON.parse(app.lobby.snapshot_for(table).table['game_options'])
  errors << [variant, app.notices] unless saved && current == options && game.validation_error(options, player_count: 1)
end
assert(errors.empty?, "Waiting room edits blocked by start requirements: #{errors.inspect}")
puts 'PASS variant-specific minimum before start'
