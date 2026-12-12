require_relative '../support/table_lifecycle_controls_2'

def own_table(variant)
  $game_room_test_user = 'Alice'
  broker = NativeLiveSessionsBroker.new
  app = LifecycleApp.new(broker)
  game = GameRoomGames::Krowa.new
  table = app.lobby.create_table(name: 'Solo', game: game.id, owner: 'Alice', private_table: true,
    game_options: JSON.generate(game.table_creation_options('variant'=>variant))).table
  other = GameRoomTransport.new(ProgramDouble.new(broker.endpoint('Bob')))
  app.transport.invite_user(table_id: app.lobby.table_id(table), user: 'Bob', metadata: {})
  assert(other.join_room(table, 'Bob') == :joined, 'Fixture did not join the room')
  other.set_observer(table, true, actor: 'Bob')
  assert(app.lobby.snapshot_for(table, force: true).game_participants == ['Alice'], 'Bob is not observing')
  [app, table, game, other]
end

failures = []
app, table, game, guest = own_table('random')
app.form_answer = game.table_creation_options('variant'=>'daily')
changed = app.send(:change_table_game_options, table)
snapshot = app.lobby.snapshot_for(table)
failures << :saved_if_observed if changed || app.notices.empty? || game.options_from_json(snapshot.table['game_options'])['variant'] != 'random'

# A previously confirmed guest can remain at the table, or win the
# ownership election. Neither may spend another account's daily attempt.
[:observer, :transfer].each do |scenario|
  app, table, game, guest = own_table('daily')
  if scenario == :transfer
    app.transport.transfer_room_owner(table, 'Bob')
    $game_room_test_user = 'Bob'
    app.instance_variable_set(:@transport, guest)
    app.lobby.instance_variable_set(:@transport, guest)
    app.games.instance_variable_set(:@transport, guest)
  end
  app.define_singleton_method(:game_local_services) { {} }
  state = app.send(:load_room_state, table, title: 'State', force: true)
  assert(app.lobby.owner_of(state.room.table) == Session.name, 'Fixture did not become owner')
  state.game.define_singleton_method(:build_start_guard) do |*args, **keys|
    Object.new.tap do |guard|
      guard.define_singleton_method(:consume) { |*| failures << scenario; 'Fixture must not consume' }
    end
  end
  result = app.send(:start_new_game, table, state: state)
  failures << [:start, scenario] if result || app.notices.empty?
end
assert(failures.empty?, "Daily variant admitted a guest: #{failures.inspect}")
app, table, game, guest = own_table('daily')
guest.deactivate_table(table_id: table)
app.define_singleton_method(:game_local_services) { {} }
state = app.send(:load_room_state, table, title: 'State', force: true)
assert(state.room.members == ['Alice'], 'Fixture retains observer')
checks = []
state.game.define_singleton_method(:build_start_guard) do |*args, **keys|
  Object.new.tap do |guard|
    guard.define_singleton_method(:consume) do |_, &recheck|
      checks << recheck.call
      app.transport.invite_user(table_id: app.lobby.table_id(table), user: 'Bob', metadata: {})
      assert(guest.join_room(table, 'Bob') == :joined, 'Fixture did not rejoin')
      guest.set_observer(table, true, actor: 'Bob')
      checks << recheck.call
      checks.last || 'Unexpected start'
    end
  end
end
app.send(:start_new_game, table, state: state)
assert(checks.length == 2 && !checks.first && checks.last == app.notices.last && checks.last, "Late observer not detected: #{checks.inspect}")
%w[random daily].each do |target|
  app, table, game, guest = own_table('race')
  guest.deactivate_table(table_id: table)
  app.transport.set_observer(table, true, actor: 'Alice')
  app.form_answer = game.table_creation_options('variant'=>target)
  assert(!app.send(:change_table_game_options, table) && !app.notices.empty?,
    "Owner locked into observation for #{target}")
end
puts 'PASS Daily Krowa checks all table members before saving and charging a start'
