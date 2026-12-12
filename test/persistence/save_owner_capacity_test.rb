require_relative '../support/saved_games_ui'

$game_room_test_user = 'Alice'
game = GameRoomGames::MilleBornes.new
failures = []
[:before, :after].each do |when_to_replace|
  broker = NativeLiveSessionsBroker.new
  app = SaveAppDriver.new(broker)
  options = JSON.generate(game.table_creation_options)
  table = app.lobby.create_table(name: 'Full table', game: game.id, owner: 'Alice', game_options: options).table
  7.times { assert(app.lobby.add_bot(table).updated?, 'Could not add bot') }
  players = app.lobby.snapshot_for(table).game_participants
  session = app.games.start_session(table: table, game: game.id, players: players, options: options)
  assert(players.length == 8, "Unexpected seats: #{players.inspect}")
  app.games.append_events(session: session, sequence: app.games.next_sequence(session, []), actor: 'Alice', controller: true,
    events: [GameRoomServerRandom.seed_command(action: 'deal', round: 1)])
  before = app.games.snapshot_for(session)
  replay = game.replay(before.session, before.events, app.games)
  assert(replay.state[:hands].length == 8, "Fixture did not deal eight hands: #{[replay.state[:phase], before.events.size, game.validation_error(game.default_options, player_count: 8)].inspect}")
  replace = -> { app.transport.replace_game_player(table, session_id: session['__id'], player: 'Alice', replacement: nil) }
  replace.call if when_to_replace == :before
  confirms = 0
  app.define_singleton_method(:confirm) do |_|
    confirms += 1
    replace.call if when_to_replace == :after
    true
  end
  saved = app.send(:save_current_game, table, session, game)
  alive = app.transport.current_room('Alice') && !broker.cores.values.first.closed
  good = !saved && alive && confirms == (when_to_replace == :before ? 0 : 1) &&
    app.send(:saved_games).list.empty? && app.notices.one? && app.notices.first.include?('8') &&
    !app.games.snapshot_for(session, force_events: true).session['__frozen']
  failures << [when_to_replace, saved, alive, confirms, app.notices] unless good
end
assert(failures.empty?, "Unrestorable save: #{failures.inspect}")
puts 'PASS full saved table must still have a seat for the account owner'
