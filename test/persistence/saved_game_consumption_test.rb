require_relative "../support/saved_games_ui"

# Exercise the application's resume boundary, not just the non-consuming
# archive/transport primitives. Every resource and table here is in memory.
class SavedGameConsumptionScenario
  attr_reader :app, :broker, :game, :table, :session, :saved, :resources

  def initialize
    $game_room_test_user = "Alice"
    @broker = NativeLiveSessionsBroker.new
    @app = SaveAppDriver.new(broker)
    @resources = app.instance_variable_get(:@save_resources)
    @game = GameRoomGames::FourInARow.new
    @table = app.lobby.create_table(name: "Consume save", game: game.id, owner: "Alice",
      game_options: JSON.generate(game.default_options)).table
    join_bob
    @session = app.games.start_session(table: table, game: game.id, players: %w[Alice Bob], options: table["game_options"])
    3.times do
      drop("Alice", 0)
      drop("Bob", 1)
    end
    assert(!replay.finished?, "fixture ended before saving")
    assert(app.send(:save_current_game, table, session, game), "fixture could not be saved")
    @saved = saves.fetch(saves.list.fetch(0).fetch("id"))
    @table = app.send(:create_saved_game_table, saved)
    assert(table && saves.fetch(saved["id"]) == saved, "waiting room consumed its archive")
  end

  def saves; app.send(:saved_games); end

  def join_bob
    @bob = GameRoomTransport.new(ProgramDouble.new(broker.endpoint("Bob", fresh: true)))
    row = @bob.discover_rooms.find { |item| item["__id"] == table["__id"] }
    assert(@bob.establish_membership(table_id: table["__id"], owner: "Alice", capacity: 8,
      user: "Bob", table: row), "Bob could not join")
  end

  def resume
    result = app.send(:resume_saved_game_at_table, table, app.room_state(table))
    @session = result if result
    result
  end

  def replay
    snapshot = app.games.snapshot_for(session, force_events: true)
    game.replay(snapshot.session, snapshot.events, app.games)
  end

  def drop(actor, column)
    snapshot = app.games.snapshot_for(session, force_events: true)
    status, plan = game.action_for({"kind" => "grid", "action" => "select", "x" => column, "y" => 0},
      game.replay(snapshot.session, snapshot.events, app.games), actor)
    assert(status == :ok, "fixture selected an illegal move: #{status}")
    app.games.append_events(session: session, sequence: app.games.next_sequence(session, snapshot.events),
      actor: actor, controller: true, events: plan.events)
    assert(replay.accepted_events.length == snapshot.events.length + 1, "fixture move was not accepted")
  end

  def close
    app.transport.deactivate_table(table_id: table["__id"])
  end
end

# A raw stack receipt is not a validated game; a lost receipt can still
# describe a published start. Account for both directions of the race.
%i[after before throttled displaced handed_over].each do |edge|
  fixture = SavedGameConsumptionScenario.new
  begin
    fixture.join_bob
    app, table = fixture.app, fixture.table
    core = fixture.broker.cores.fetch(table.fetch('__live_session_id'))
    host = core.views.find { |view| view.user == 'Alice' }
    guest = fixture.instance_variable_get(:@bob)
    transfer = lambda do
      host.transfer_ownership(core.participants.fetch('bob'))
      guest.room_snapshot(table, force: true)
    end
    original = host.method(:stack_push)
    fixture.broker.automatic_delivery = false if %i[after before].include?(edge)
    attempts = 0
    reads = nil
    host.define_singleton_method(:stack_push) do |packet, **args|
      next original.call(packet, **args) unless packet['kind'] == 'game_started'
      attempts += 1
      if edge == :throttled
        reads = self.calls[:read]
        throttle = EltenAPI::LiveSessions::Error.new('rate limit')
        throttle.define_singleton_method(:retry_after) { 95 }
        raise throttle
      end
      transfer.call if edge == :displaced
      self.fail_next_push = edge if %i[after before].include?(edge)
      original.call(packet, **args).tap { transfer.call if edge == :handed_over }
    end
    result = fixture.resume
    assert(reads && reads == host.calls[:read], 'Ignored backoff during recovery') if edge == :throttled
    published = app.games.session_for_table(table, force: true)
    accepted = %i[after handed_over].include?(edge)
    assert(attempts == 1 && !!published == accepted, "#{edge}: wrong ledger or retried start")
    assert(!!result == accepted && fixture.saves.list.empty? == accepted,
      "#{edge}: private save consumption did not match the confirmed activation")
    assert(!accepted || fixture.replay.accepted_events.size == 6, 'Missing moves after confirmation')
  ensure
    fixture.close
  end
end

# A roster validated by the UI can change before the task, or between two
# acknowledged archive chunks. Never publish or consume a save in that gap.
[:delayed_observer, :archive, :before_start, :owner].each do |when_changed|
  fixture = SavedGameConsumptionScenario.new
  begin
    fixture.join_bob
    app, table = fixture.app, fixture.table
    stale = app.room_state(table)
    core = fixture.broker.cores.fetch(table.fetch('__live_session_id'))
    host = core.views.find { |view| view.user == 'Alice' }
    guest = core.views.find { |view| view.user == 'Bob' }
    original = host.method(:stack_push)
    changed = false
    observer = fixture.instance_variable_get(:@bob)
    fixture.broker.automatic_delivery = false if when_changed == :delayed_observer
    host.define_singleton_method(:stack_push) do |packet, **args|
      result = original.call(packet, **args)
      if !changed && packet['kind'] == 'game_archive'
        changed = true
        case when_changed
        when :owner then host.transfer_ownership(core.participants.fetch('bob'))
        when :delayed_observer then observer.set_observer(table, true, actor: 'Bob')
        else guest.leave
        end
      end
      result
    end
    guest.leave if when_changed == :before_start
    resumed = app.send(:resume_saved_game_at_table, table, stale)
    assert(changed || when_changed == :before_start, 'Did not reach the import boundary')
    assert(!resumed && core.entries.none? { |e| e.dig('packet', 'kind') == 'game_started' },
      "Restore published after a roster change: #{when_changed}")
    assert(fixture.saves.fetch(fixture.saved['id']) == fixture.saved, 'Failed import consumed the saved game')
    expected = when_changed == :owner ? 'Only the table master may start a game.' : 'Waiting for these players: Bob.'
    assert(app.notices.last == expected, "Wrong roster error: #{app.notices.last}")
    unless when_changed == :owner
      fixture.broker.automatic_delivery = true
      when_changed == :delayed_observer ? observer.set_observer(table, false, actor: 'Bob') : fixture.join_bob
      assert(fixture.resume && fixture.saves.list.empty?, 'Return did not allow a clean retry')
      assert(fixture.replay.accepted_events.size == 6, 'Retry lost or duplicated game actions')
    end
  ensure
    fixture.close
  end
end

# Older files could mark a human slot as bot-controlled. Only actual named
# bots survive the modern projection. Never start or consume it without Bob.
legacy = SavedGameConsumptionScenario.new
begin
  app, store = legacy.app, legacy.saves
  row = legacy.saved.merge('controllers'=>{'Bob'=>'bot'})
  row['checksum'] = store.send(:checksum,row)
  store.define_singleton_method(:fetch) { |id| row if id == row['id'] }
  app.define_singleton_method(:saved_games) { store }
  legacy.close
  invited = []
  app.define_singleton_method(:deliver_table_invitation) { |_, person, **| invited << person; true }
  table = app.send(:create_saved_game_table,row)
  legacy.instance_variable_set(:@table,table)
  resumed = legacy.resume
  assert(!resumed && invited == ['Bob'] && store.list.any?, 'A stored controller bypassed the absent player and consumed the save')
  data = store.restored_data(row,game:legacy.game,table_id:table['__id'])
  rejected = false
  begin
    app.games.restore_session(table:table,game:legacy.game.id,players:data[:players],options:row['options'],
      restore:data.merge(controllers:row['controllers']))
  rescue ArgumentError => error
    rejected = error.message.include?('roles changed')
  end
  assert(rejected, 'The native start admitted a missing human')
  legacy.join_bob
  assert(legacy.resume && store.list.empty?, 'Cannot resume with the original human present')
ensure
  legacy.close
end

race = SavedGameConsumptionScenario.new
begin
  race.join_bob
  stale = race.app.room_state(race.table)
  race.app.games.start_session(table: race.table, game: race.game.id, players: %w[Alice Bob],
    options: race.table['game_options'])
  started = race.app.send(:resume_saved_game_at_table, race.table, stale)
  assert(race.saves.fetch(race.saved['id']) == race.saved, 'A different game consumed the unused save')
  assert(!started, 'An unrelated session was reported as restored')
ensure
  race.close
end

small = SavedGameConsumptionScenario.new
begin
  small.join_bob
  small.broker.cores.fetch(small.table['__live_session_id']).stack_entries = 8
  assert(!small.resume && small.saves.fetch(small.saved['id']) == small.saved, 'Failed import used up the save')
  assert(small.app.notices.last.to_s.include?('too large for this table'), 'Small stack reported as bad archive')
ensure
  small.close
end

scenario = SavedGameConsumptionScenario.new
app, saves = scenario.app, scenario.saves
assert(scenario.resume.nil? && saves.fetch(scenario.saved["id"]), "missing player consumed the save")
scenario.join_bob
app.games.define_singleton_method(:restore_session) { |**| raise EltenAPI::LiveSessions::TimeoutError, "restore denied" }
assert(scenario.resume.nil? && saves.fetch(scenario.saved["id"]), "unconfirmed restoration consumed the save")
app.games.singleton_class.remove_method(:restore_session)

# Check the deletion ordering against the actual restored stack. An unrelated
# archive must remain untouched even when the game eventually finishes.
deletion = scenario.resources.method(:delete)
scenario.resources.define_singleton_method(:delete) do |id, **options|
  state = app.room_state(scenario.table)
  assert(state.session && state.replay.accepted_events.length == scenario.saved["events"].length,
    "archive deletion preceded the restored game")
  deletion.call(id, **options)
end
other = Marshal.load(Marshal.dump(scenario.saved))
other["id"] = SecureRandom.uuid
other["checksum"] = saves.send(:checksum, other)
saves.persist(other)
resumed = scenario.resume
assert(resumed && !saves.fetch(scenario.saved["id"]), "confirmed restore kept its archive")
assert(saves.fetch(other["id"]) == other, "resume deleted another saved game")
assert(app.send(:start_new_game, scenario.table, state: app.room_state(scenario.table))["__id"] == resumed["__id"],
  "opening the resumed game tried to load the removed archive")
scenario.drop("Alice", 0)
assert(scenario.replay.finished? && scenario.replay.winner == "Alice", "resumed board could not finish")
assert(saves.list.map { |item| item["id"] } == [other["id"]], "completion recreated the consumed archive")
scenario.close

# A resumed game can be saved again, but only with its current progress and a
# new archive identity. The old checkpoint cannot be played twice.
scenario = SavedGameConsumptionScenario.new
scenario.join_bob
assert(scenario.resume, "second fixture did not resume")
scenario.drop("Alice", 2)
assert(scenario.app.send(:save_current_game, scenario.table, scenario.session, scenario.game), "resumed game could not be saved again")
fresh = scenario.saves.fetch(scenario.saves.list.fetch(0).fetch("id"))
assert(fresh["id"] != scenario.saved["id"] && fresh["events"].length == 7, "new save reused the old checkpoint")
assert(scenario.saves.fetch(scenario.saved["id"]).nil?, "saving again resurrected the old archive")

# Lost deletion replies are reconciled; real failures warn without treating
# an accepted restoration as damaged or starting the game twice.
[:lost_reply, :denied, :ignored, :status_timeout, :cancelled_restore].each do |failure|
  scenario = SavedGameConsumptionScenario.new
  scenario.join_bob
  case failure
  when :lost_reply
    scenario.resources.lost_delete_reply = true
  when :denied
    scenario.resources.define_singleton_method(:delete) { |*args, **| raise IOError, "delete denied" }
  when :ignored
    scenario.resources.define_singleton_method(:delete) { |*args, **| nil }
  when :status_timeout
    scenario.app.lobby.define_singleton_method(:set_game_active) { |*| raise EltenAPI::LiveSessions::TimeoutError, "status reply lost" }
  when :cancelled_restore
    # run_network_task returns nil for cancellation, without a confirmed session.
    scenario.app.games.define_singleton_method(:restore_session) { |**| nil }
  end
  resumed = scenario.resume
  remains = scenario.saves.fetch(scenario.saved["id"]) != nil
  warned = scenario.app.notices.any? { |text| text.is_a?(String) && text.include?("saved copy could not be deleted") }
  if failure == :cancelled_restore
    assert(resumed.nil? && remains && !warned, "cancelled restore consumed or misreported its save")
  else
    assert(resumed && scenario.app.games.session_for_table(scenario.table)["__id"] == resumed["__id"],
      "#{failure}: accepted game was lost")
    cleanup_failed = [:denied, :ignored].include?(failure)
    assert(remains == cleanup_failed && warned == cleanup_failed, "#{failure}: cleanup status is misleading")
    assert(!scenario.app.notices.include?("This saved game is not compatible with this version or is damaged."),
      "#{failure}: confirmed restore was reported as damaged")
  end
  scenario.close
end
puts "PASS saved-game consumption: confirmed restore, waiting, failures, exact archive, completion and saving again"
