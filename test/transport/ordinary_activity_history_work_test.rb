require_relative '../support/native_room_harness'
require_relative '../../games/war'
require_relative '../../lib/table_activity_repository'
include GameRoomTest::Assertions

game = GameRoomGames::War.new
room = NativeRoomHarness.new(game: game, users: %w[Alice Bob], options: game.normalize_options('battle_limit'=>300, 'deck'=>'full'))
room.start
host = room.users.first
ctx = GameRoomGames::ActionContext.new(random_source: GameRoomRandom::SeededSource.new(29), table_owner: host, now: 1_800_000_000)
room.view(host).next_random_values = [1] * 16
room.submit(host, nil, context: ctx)
transport = room.transports.fetch(host)
activity = TableActivityRepository.new(server_tables: Object.new, transport: transport)
read = -> { room.as(host) { activity.entries_for(room.table, viewer: host).map { |e| [e.id, e.created_at, e.actor, e.message] } } }
chat = ->(user, message) { room.as(user) { room.transports.fetch(user).append_activity(table: room.table, kind: 'chat', actor: user, message: message) } }
chat.call('Alice', 'first')
chat.call('Bob', 'second')
original = read.call
assert_equal([%w[Alice first], %w[Bob second]], original.map { |e| e.last(2) })

# An ordinary game action changes the native stack but cannot change a chat
# row. Measure real packet access, not an absolute duration or a helper name.
hits = 0
probe = Module.new do
  define_method(:packet) do
    hits += 1 if Thread.current[:count_ordinary_activity_packets]
    super()
  end
end
GameRoomLiveSessionStore::Record.prepend(probe)
work = [16, 96].map do |total|
  while room.events(host).size < total
    replay = room.replay(host)
    who = replay.current_player
    room.submit(who, game.legal_actions(replay, who, context: ctx).first, context: ctx, replay: replay)
  end
  room.repositories.fetch(host).snapshot_for(room.session, read_only: true)
  hits = 0
  begin
    Thread.current[:count_ordinary_activity_packets] = true
    assert_equal(original, read.call)
  ensure
    Thread.current[:count_ordinary_activity_packets] = nil
  end
  hits
end
assert(work.first.positive? && work.last <= work.first + 5, "Unchanged chat reread ordinary moves: #{work.inspect}")

# A corrected timestamp with an unchanged sequence/message ID must be seen.
store = transport.instance_variable_get(:@live_store)
tid = room.table.fetch('__id')
row = store.instance_variable_get(:@rooms).fetch(tid).records.find { |r| r.packet['kind'] == 'room_activity' }
row.estimated_time = true
corrected_time = row.created_at + 7
store.send(:ingest_record, tid, sequence: row.sequence, message_id: row.message_id, sender: row.sender,
  packet: row.packet, created_at: corrected_time)
corrected = original.map(&:dup)
corrected.first[1] = corrected_time
assert_equal(corrected, read.call)
chat.call('Bob', 'third')
latest = read.call
assert_equal(corrected, latest.take(2))
assert_equal(%w[Bob third], latest.last.last(2))
assert_equal(3, latest.size)
puts "PASS ordinary War activity: two stable chat rows at 16/96 events (#{work.join('/')} packet reads), corrected timestamp and later chat"
