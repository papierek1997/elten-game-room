require_relative "../../support/ui"
require_relative "../../support/elten_array_shuffle"
require_relative "../../../lib/game_surfaces"
require_relative "../../../games/taboo"
require_relative "../../support/assertions"
include GameRoomTest::Assertions

players = %w[Alice Bob Carol Dave]
repo = Object.new
repo.define_singleton_method(:players_for) { |_| players }
repo.define_singleton_method(:actor_of) { |row, _| row.fetch('actor') }
repo.define_singleton_method(:event_id) { |row| row.fetch('__id') }
game = GameRoomGames::Taboo.new
options = game.normalize_options('turns_each' => 10, 'turn_seconds' => 300)
session = {'options' => JSON.generate(options), '__insertion_user' => 'Alice'}
state = game.initial_state(players, options)
rows = []
emit = ->(action, actor, extra = {}) do
  data = {'revision' => state[:revision], 'action' => action, 'time' => state[:time]+1, 'token' => game.token(state)}.merge(extra)
  assert_equal(:ok, game.send(:apply, state, data, actor, rows.size+1, []))
  GameRoomActionPayload.commands(game.id, data).each do |cmd|
    rows << {'__id' => rows.size+1, 'actor' => actor, 'action' => cmd.action, 'value' => cmd.value}
  end
end
emit.call('deal', 'Alice', 'seed' => '1'*32)
12.times do
  giver = state[:current_player]
  emit.call('start', giver)
  emit.call('begin', 'Alice', 'time' => state[:deadline])
  45.times { emit.call('correct', giver) }
  emit.call('timeout', 'Alice', 'time' => state[:deadline])
  emit.call('approve', 'Alice')
end

# A cold replay owns its state. Every move must not recursively copy the
# entire deck or every past turn; one reconstruction spans two cycles here.
visits = 0
trace = TracePoint.new(:call) { |e| visits += 1 if e.self.equal?(game) && e.method_id == :clone_state }
replay = trace.enable { game.replay(session, rows, repo) }
assert_equal(rows, replay.accepted_events)
%i[used deck scores rotations turn phase revision].each do |key|
  assert_equal(state[key], replay.state[key], "Cold replay: #{key}")
end
assert(visits < state[:revision] * 2, "Unbounded copying in Taboo: #{visits} visits")
before = Marshal.dump(replay.state)
status, = game.action_for({'action' => 'start', 'token' => game.token(replay.state)}, replay, state[:current_player],
  context: GameRoomGames::ActionContext.new(now: state[:time]+1))
assert_equal(:ok, status)
assert_equal(before, Marshal.dump(replay.state), 'Planning mutated the caller’s state')
puts 'PASS Taboo long replay: full deck rollover and no repeated tree copying'
