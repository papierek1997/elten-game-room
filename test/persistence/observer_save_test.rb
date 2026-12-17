require_relative "../support/saved_games_ui"

broker = NativeLiveSessionsBroker.new
app = SaveAppDriver.new(broker)
$game_room_test_user = "Alice"
game = GameRoomGames::TicTacToe.new
table = app.lobby.create_table(name: "Observer save",game: game.id,owner: "Alice",game_options: "{}").table
app.lobby.set_observer(table,"Alice",true)
guests = %w[Bob Carol].to_h do |name|
  guest = GameRoomTransport.new(ProgramDouble.new(broker.endpoint(name)))
  assert(guest.establish_membership(table_id: table["__id"],owner: "Alice",capacity: 8,user: name,table: guest.discover_rooms.first), "guest could not join")
  [name, guest]
end
session = app.games.start_session(table: table, game: game.id, players: %w[Bob Carol], options: JSON.generate(game.new_game_options({})))
repositories = guests.to_h do |name, transport|
  [name, GameRepository.new(ProgramDouble.new(broker.endpoint(name)), transport: transport, server_tables: {})]
end
context = GameRoomGames::ActionContext.new(server_random: true)
submit = lambda do |actor, &selection|
  $game_room_test_user = actor
  repo = repositories.fetch(actor)
  snap = repo.snapshot_for(session)
  replay = game.replay(snap.session, snap.events, repo)
  status, plan = game.action_for(selection.call(replay), replay, actor, context: context)
  assert(status == :ok, "native action for #{actor} rejected: #{status}")
  repo.append_events(session: snap.session, sequence: repo.next_sequence(snap.session, snap.events), actor: actor, events: plan.events)
  snap = repo.snapshot_for(session)
  game.replay(snap.session, snap.events, repo)
end
opened = submit.call('Bob') { |replay| game.automatic_action(replay, 'Bob', context: context) }
opener = opened.current_player
assert(%w[Bob Carol].include?(opener), 'server draw did not choose a first player')
played = submit.call(opener) { |replay| game.legal_actions(replay, opener, context: context).first }
$game_room_test_user = "Alice"
confirmed_replay = nil
saved = app.send(:save_current_game, table, session, game) { |replay| confirmed_replay = replay }
assert(saved, "observer owner could not save")
assert(confirmed_replay && confirmed_replay.board == played.board && confirmed_replay.players == %w[Bob Carol],
  'Post-save callback did not receive the confirmed replay')
saved = app.send(:saved_games).fetch(app.send(:saved_games).list.first["id"])
assert(saved["players"] == %w[Bob Carol] && saved["owner"] == "Alice", "owner substituted for player")
assert(saved["events"].map { |row| row.fetch("action") } == %w[tic_tac_toe_start place], "save lost opening draw or move")
new_table = app.send(:create_saved_game_table,saved)
assert(new_table && app.room_state(new_table).room.observers.include?("Alice"), "restored founder is not an observer")
assert(app.send(:resume_saved_game_at_table,new_table,app.room_state(new_table)) == nil, "missing seats silently filled")
%w[Bob Carol].each do |name|
  guest = GameRoomTransport.new(ProgramDouble.new(broker.endpoint(name,fresh: true)))
  assert(guest.establish_membership(table_id: new_table["__id"],owner: "Alice",capacity: 8,user: name,table: guest.discover_rooms.first), "guest could not rejoin")
end
resumed = app.send(:resume_saved_game_at_table,new_table,app.room_state(new_table))
assert(resumed && app.games.players_for(resumed) == %w[Bob Carol], "restore changed seats")
snapshot = app.games.snapshot_for(resumed)
replayed = game.replay(snapshot.session,snapshot.events,app.games)
assert(played.board.flatten.compact.size == 1 && played.current_player != opener, "fixture did not advance")
assert(replayed.board == played.board && replayed.current_player == played.current_player, "restore lost board or next player")
assert(app.room_state(new_table).room.observers.include?("Alice"), "start removed observer role")
begin
  GameRoomSavedGameArchive.new(app,owner: "Bob").validate(saved,game: game)
  raise "foreign archive accepted"
rescue ArgumentError
end
puts "PASS owner-observer: save/close/create/invite/wait/restore original seats and preserve archive ownership"
