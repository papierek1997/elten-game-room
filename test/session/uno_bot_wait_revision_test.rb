require_relative '../support/session_runner'

# The confirmed deal puts the bot after dealer Alice. A frozen test clock
# keeps the ordinary thinking gate open while the runner polls it.
game = GameRoomGames::Uno.new
h = NativeRoomHarness.new(game: game, users: ['Alice'], bots: 1,
  options: game.default_options.merge('interceptions' => true, 'bot_delay' => 5))
h.start
runner = runner_for(h)
begin
  tick = 50.0
  runner.instance_variable_set(:@turn, GameRoomBots::TurnController.new(clock: -> { tick }))
  h.view('Alice').next_random_values = [1] * 16
  context = GameRoomGames::ActionContext.new(random_source: GameRoomRandom::SeededSource.new(29), now: 1_800_000_000)
  h.submit('Alice', {'kind' => 'command', 'action' => 'deal'}, context: context)
  initial = h.replay('Alice')
  assert(GameRoomParticipants.bot?(initial.current_player), 'Fixture must begin on the bot')
  reads = Hash.new(0).compare_by_identity
  trace = TracePoint.new(:call) do |event|
    reads[event.binding.local_variable_get(:replay)] += 1 if event.method_id == :bot_delay_revision && event.defined_class == GameRoomGames::Uno
  end
  # Opening a table also delivers its initial membership/status refresh.
  trace.enable { step(h, runner, count: 3) }
  assert(reads.any? && reads.values.all?(1), 'Read the same confirmed projection more than once')
  prior_reads = reads.values.sum
  trace.enable { step(h, runner, count: 8) }
  assert(reads.values.sum == prior_reads, 'Idle UNO bot revisited the move history')
  assert(h.replay('Alice').accepted_events == initial.accepted_events, 'The optimisation skipped the configured thinking time')
  tick += 5
  step(h, runner, count: 2)
  following = h.replay('Alice')
  assert(following.accepted_events.size > initial.accepted_events.size, 'The bot did not play after its real delay')
ensure
  runner.close
end
puts 'PASS UNO stable bot wait: one read per confirmed snapshot and the configured delay still gates the actual move'
