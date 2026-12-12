require_relative '../../support/quiz_party_review_regressions'
require_relative '../../support/session_runner'

# The host skips the question. Both named bots know the answer; the common
# pacing must apply to deciding, not a second time to publishing a saved pick.
[0, 5].each do |delay|
  $quiz_regression_now = 1000
  fixture = QuizReviewFixture.new(['Alice'], bots: 2, answer_time: 10, bot_delay: delay)
  room = fixture.h
  runner = runner_for(room)
  begin
    clock = -> { $quiz_regression_now.to_f }
    runner.instance_variable_set(:@clock, GameRoomSessionClock.new(sample: clock, elapsed: clock, wall: clock))
    runner.instance_variable_get(:@turn).instance_variable_set(:@clock, clock)
    planner = runner.instance_variable_get(:@planning_game)
    planner.instance_variable_set(:@bot_strategy, GameRoomGames::QuizParty::BotStrategy.new(knowledge_percent: 100))
    bots = room.replay('Alice').state[:players].drop(1)
    assert(bots.size == 2, 'Expected two ordinary bots')
    state = nil
    0.upto(20) do |elapsed|
      fixture.advance(1000 + elapsed)
      step(room, runner, count: 4)
      state = room.replay('Alice').state
      if elapsed < delay
        assert(state[:commitments].empty?, 'The bot skipped its thinking delay')
      elsif elapsed == 9
        assert(bots.all? { |bot| state[:commitments][bot] }, 'Both bots must have answered before the deadline')
      end
      break if state[:phase] == :starting
    end
    assert(state[:phase] == :starting, "Question not settled: #{state[:phase]}")
    assert(state[:scores].values_at(*bots) == [1, 1], "Lost a correct answer with delay #{delay}: #{state[:scores]}")
  ensure
    runner.close
  end
end
puts 'PASS Quiz: two correct timed bot answers with a silent host and zero or maximum thinking delay'
