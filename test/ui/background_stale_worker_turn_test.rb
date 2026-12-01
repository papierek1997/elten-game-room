require_relative '../support/background_help_game_screen'
require_relative '../support/session_runner'

def check_old_worker(seat_change:)
  h, screen = screen_fixture(GameRoomGames::FourInARow.new)
  if seat_change
    h.add_client('Carol')
    assert(h.join('Carol'), 'Stand-in could not join')
  end
  covered = false
  runner = runner_for(h, 'Alice', covered: -> { covered })
  screen.instance_variable_set(:@session_runner, runner)
  screen.instance_variable_set(:@runner_covered, -> { covered })
  sounds, speech = [], []
  original_play = GameRoomSounds.method(:play)
  GameRoomSounds.define_singleton_method(:play) { |_program, asset, **| sounds << asset; nil }
  ProgramDouble.define_singleton_method(:normalized_settings) { {'background_turn_sound'=>true, 'background_table_speech'=>true} }
  screen.define_singleton_method(:speak) { |text, **| speech << text }
  visit = 0
  begin
    screen.define_singleton_method(:wait_for_action) do |replay, _revision|
      if (visit += 1) == 1
        step(h, runner)
        assert(runner.presentation_snapshot.replay.current_player == 'Alice', 'Worker did not capture the opening decision')
        if seat_change
          h.as('Alice') do
            guard = h.repositories['Alice'].control_change_guard(table:h.table, game:h.game, session:h.session, player:'Alice', replacement:'Carol')
            assert(h.transports['Alice'].replace_game_player(h.table,session_id:h.session['__id'],player:'Alice',replacement:'Carol',control_guard:guard),
              'Guard did not admit the stand-in')
          end
        else
          h.write('Alice', [GameRoomGames::EventCommand.new(action:'drop', value:'1')])
        end
        next :refresh
      end
      expected_turn, expected_count = seat_change ? ['Carol',0] : ['Bob',1]
      assert(visit == 2 && replay.current_player == expected_turn && replay.accepted_events.size == expected_count,
        'Expected the new foreground turn when the handoff does not yet reach the worker')
      assert(runner.presentation_snapshot.replay.current_player == 'Alice', 'Worker should still hold its older packet')
      before = [sounds.dup, speech.dup]
      covered = true
      send(:present_background_session, runner)
      assert([sounds, speech] == before, 'Covering the form signalled the turn from before the foreground move')
      step(h, runner, count:3)
      3.times { send(:present_background_session, runner) }
      assert([sounds, speech] == before, 'Catching up duplicated a move, turn or sound')
      next :back if seat_change
      h.write('Bob', [GameRoomGames::EventCommand.new(action:'drop', value:'2')])
      step(h, runner, count:3)
      3.times { send(:present_background_session, runner) }
      assert(sounds.count('ding') == before.first.count('ding') + 1, 'The next real decision was lost or repeated')
      :back
    end
    assert(screen.run == :back, 'Foreground screen did not return normally')
  ensure
    runner.close
    GameRoomSounds.define_singleton_method(:play, original_play)
    ProgramDouble.singleton_class.remove_method(:normalized_settings)
  end
end
check_old_worker(seat_change:false)
check_old_worker(seat_change:true)
puts 'PASS cover between foreground move/seat change and worker tick: no stale turn; one signal for the next real decision'
