require_relative '../support/session_runner'
require_relative '../support/replay_snapshot'
require_relative '../support/snapshot_work'
require_relative '../../games/war'

game = GameRoomGames::War.new
room = NativeRoomHarness.new(game: game, users: %w[Alice Bob], options: game.normalize_options('deck'=>'full','battle_limit'=>300))
room.start
room.add_client('Carol')
assert(room.join('Carol'))
room.as('Alice') { room.transports.fetch('Alice').set_observer(room.table, true, actor: 'Alice', subject: 'Carol') }
ctx = GameRoomGames::ActionContext.new(random_source: GameRoomRandom::SeededSource.new(29),
  server_random: true, table_owner: 'Alice', now: 1_800_000_000)
room.view('Alice').next_random_values = [1] * 16
room.submit('Alice', game.automatic_action(room.replay('Alice'), 'Alice', context: ctx), context: ctx)
play = lambda do
  replay = room.replay('Alice')
  actor = replay.current_player
  room.as(actor) do
    writer = room.repositories.fetch(actor)
    latest = writer.snapshot_for(room.session, read_only: true)
    status, plan = game.action_for(game.legal_actions(replay, actor).first, replay, actor, context: ctx)
    assert(status == :ok, 'The seat currently in turn must have a legal play')
    writer.append_events(session: latest.session, sequence: writer.next_sequence(latest.session, latest.events),
      actor: actor, events: plan.events)
  end
end
20.times { play.call }
old = room.replay('Alice')
room.as('Alice') { room.transports.fetch('Alice').replace_game_player(room.table, session_id: room.session['__id'], player: 'Bob', replacement: 'Carol') }
repo = room.repositories.fetch('Alice')
read = -> { repo.snapshot_for(room.session, read_only: true) }
model = GameRoomGames::War.new
measure = lambda do |snapshot, check_append: false|
  counts = Hash.new(0)
  trace = TracePoint.new(:call) do |ev|
    counts[ev.method_id] += 1 if ev.self.equal?(model) && %i[map_seat_event apply_replay_event].include?(ev.method_id)
  end
  replay = -> { trace.enable { model.replay(snapshot.session, snapshot.events, repo) } }
  current = check_append ? GameRoomTest::SnapshotWork.without_prefix_walk(&replay) : replay.call
  slow = GameRoomGames::War.new.replay(snapshot.session, snapshot.events.to_a, repo)
  assert(GameRoomTest::ReplaySnapshot.capture(current) == GameRoomTest::ReplaySnapshot.capture(slow),
    'Cached native seat projection changed the public game, its history or the original accepted events')
  [current, counts]
end
snapshot = read.call
first, = measure.call(snapshot)
assert(first.players == %w[Alice Carol] && first.history == old.history, 'Changing seats rewrote the old narration')
same, work = measure.call(snapshot)
assert(work.empty?, 'Polling remapped or replayed old public moves')
assert(first.history.is_a?(GameRoomSnapshot::HistoryLog) && same.history.equal?(first.history),
  'An unchanged native view deep-copied all earlier narration')
play.call
updated, work = measure.call(read.call, check_append: true)
assert(work[:map_seat_event] == 1 && work[:apply_replay_event].between?(1,2), 'One new play replayed old turns')
assert(updated.history.first.equal?(first.history.first) && updated.accepted_events.size == first.accepted_events.size + 1,
  'Old native history must remain reusable without replacing the original wire rows')
puts 'PASS authenticated public seat replacement: old names, owned history, no work on repeat, one new move on append'
