require_relative '../support/session_runner'
require_relative '../../games/axel_pong'
require_relative '../../games/audio_ball'

# The host agrees a point, but a membership change/rematch reaches the runner
# before the next form update. Both games can have rally 0 on both sides.
stale = []
[GameRoomGames::AxelPong, GameRoomGames::AudioBall].each do |klass|
  [:visible_leave, :covered_leave, :rematch].each do |scenario|
    game = klass.new
    h = NativeRoomHarness.new(game: game, users: %w[Alice Bob])
    h.start
    runner = runner_for(h)
    begin
      step(h, runner, count: 4)
      old = runner.presentation_snapshot
      action = klass == GameRoomGames::AxelPong ? 'pong_point' : 'audio_ball_point'
      publish = lambda do |view|
        data = {action => "#{view.replay.state.fetch(:rally)}:1"}
        runner.publish_view(session: view.session, replay: view.replay, busy: false,
          context: GameRoomGames::ActionContext.new(local_data: data))
      end
      publish.call(old)
      if scenario == :rematch
        h.start
      else
        runner.instance_variable_set(:@covered, -> { false }) if scenario == :visible_leave
        h.as('Bob') { h.view('Bob').leave }
      end
      step(h, runner, count: 5)
      current = runner.presentation_snapshot
      identity = GameRoomSessionContracts::SessionIdentity
      assert(identity.from_row(old.session) != identity.from_row(current.session), "No transition: #{klass}, #{scenario}")
      if scenario != :rematch
        assert(current.replay.players.any? { |name| GameRoomParticipants.bot?(name) }, 'No automatic replacement')
      end
      count = -> { h.events('Alice').count { |row| row['action'] == action } }
      if count.call != 0
        stale << [game.id, scenario]
        next
      end
      publish.call(current)
      step(h, runner, count: 4)
      assert(count.call == 1, "Fresh point missing or duplicated: #{klass}, #{scenario}")
    ensure
      runner.close
    end
  end
end
assert(stale.empty?, "Point transferred to another roster/game: #{stale.inspect}")
puts 'PASS session runner: published points belong only to their original game and control epoch'
