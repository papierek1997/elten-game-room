require_relative '../support/clock_event_contract'
require_relative '../../games/war'

game = GameRoomGames::War.new
clock = ClockEventContract::ManualTime.new(1_850_000_000)
h = NativeRoomHarness.new(game: game, users: %w[Alice Bob], clock: clock,
  options: game.normalize_options('battle_limit'=>300, 'deck'=>'full'))
h.start
host = 'Alice'
repo = h.repositories.fetch(host)
store = h.transports.fetch(host).instance_variable_get(:@live_store)
ctx = GameRoomGames::ActionContext.new(random_source: GameRoomRandom::SeededSource.new(29),
  server_random: true, table_owner: host, now: clock.now)
h.view(host).next_random_values = [1] * 16
h.submit(host, nil, context: ctx)
reads = nil
GameRoomLiveSessionStore::Record.prepend(Module.new do
  define_method(:packet) { reads += 1 if reads; super() }
end)
measure = lambda do
  expected = repo.snapshot_for(h.session, read_only: true)
  reads = 0
  snapshot = repo.snapshot_for(h.session, read_only: true)
  current = store.game_session(snapshot.session.fetch('__id'), table: h.table)
  work = reads
  reads = nil
  assert_equal(expected.session, current)
  assert_equal(expected.session, snapshot.session)
  assert(expected.events.equal?(snapshot.events), 'Unchanged history lost its owned prefix')
  work
end
work = [8, 96].map do |n|
  while (r = h.replay(host)).accepted_events.size < n
    who = r.current_player
    clock.advance(1)
    ctx.now = clock.now
    h.as(who) { h.submit(who, game.legal_actions(r, who, context: ctx).first, context: ctx, replay: r) }
  end
  measure.call
end
32.times do |index|
  h.as('Bob') { h.transports.fetch('Bob').append_activity(table: h.table, kind: 'chat', actor: 'Bob', message: "Message #{index}") }
end
work << measure.call
row = repo.snapshot_for(h.session, read_only: true).session
pause = h.as(host) { store.freeze_game(row, frozen: true) }
clock.advance(12)
resume = h.as(host) { store.freeze_game(row, frozen: false, expected_boundary: pause) }
latest = repo.snapshot_for(h.session, read_only: true).session
assert_equal(resume.message_id, latest['__game_boundary'])
assert_equal(row['__clock_offset'] + 12, latest['__clock_offset'])
assert_equal(row['__game_revision'], latest['__game_revision'])
assert(!latest['__frozen'])
assert(work.first.positive? && work.max <= work.first + 5, "Metadata reread old moves or chat: #{work.inspect}")
puts "PASS ordinary game metadata: hot reads at 8/96 moves and after 32 chats #{work.join('/')}, pause clock and revision preserved"
