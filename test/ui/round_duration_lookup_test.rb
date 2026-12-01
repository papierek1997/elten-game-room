require_relative '../support/dealt_card_games'
require_relative '../../lib/game_repository'
require_relative '../../lib/game_duration'
include GameRoomTest::Assertions

game = GameRoomGames::War.new
players = %w[Alice Bob]
session = {'created_at'=>100}
rows = GameRoomSnapshot::EventLog.from_owned((1..80).map do |id|
  {'__id'=>id, 'action'=>id == 1 ? 'deal' : 'play', 'created_at'=>100+id}
end)
history = rows.map do |event|
  GameRoomGames::HistoryEntry.new(kind: event['action'] == 'deal' ? :deal : :move, event_id: event['__id'])
end
replay = GameRoomGames::Replay.new(players: players, accepted_events: rows, history: history, state: {phase: :playing})
repo = GameRepository.new(nil, transport: Object.new)
hooks = %i[round_timing_start_kinds round_timing_start_actions round_timing_end_kinds]
reads = Hash.new(0)
watch = TracePoint.new(:call) do |call|
  name = call.method_id
  reads[name] += 1 if (call.self.equal?(game) && hooks.include?(name)) || (call.self.equal?(repo) && name == :event_id)
end
spoken = watch.enable { GameRoomDuration.text('round',game:game,replay:replay,session:session,repository:repo,now:180) }
assert_equal('Round duration: 1 minute, 19 seconds.', spoken)
assert(hooks.all? { |name| reads[name] <= 1 } && reads[:event_id] <= 1,
  "Duration rebuilt boundary definitions or scanned an indexed log: #{reads.inspect}")

# A repository with a different interpretation of the IDs must not reuse
# the native index, even when it receives the very same immutable rows.
custom = GameRepository.new(nil, transport: Object.new)
def custom.event_id(row); row.fetch('__id') + 100; end
assert_equal(101, GameRoomDuration.event_time(101, replay, session, custom))
assert_equal(nil, GameRoomDuration.event_time(1, replay, session, custom))
assert_equal(nil, GameRoomDuration.event_time(81, replay, session, repo))
puts 'PASS duration lookup: one boundary definition per request, indexed native rows and custom ID fallback'
