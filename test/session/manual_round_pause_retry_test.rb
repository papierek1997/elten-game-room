require_relative '../support/clock_event_contract'
require_relative '../support/session_runner'
require_relative '../../games/poker'

ClockEventContract.with_server_time do |time|
  f = ClockEventContract::Fixture.new(GameRoomGames::Poker.new, users: %w[Alice Bob])
  f.submit('Alice')
  time.call(1002)
  f.submit(f.replay.current_player, {'kind'=>'command','action'=>'fold'})
  h = f.h
  runner = runner_for(h, 'Alice')
  runner.instance_variable_set(:@clock, ClockEventContract.clock)
  pause, replay = f.snapshot.session, f.replay
  toggle = ->(visible) { h.as('Alice') { runner.toggle_round_pause(session:visible, replay:replay) } }
  boundaries = -> { h.core.entries.filter_map { |e| [e.dig('packet','data','frozen')] if e.dig('packet','kind') == 'game_boundary' }.flatten }
  begin
    h.broker.automatic_delivery = false
    h.view('Alice').fail_next_push = :after
    begin
      toggle.call(pause)
      raise 'Expected a lost acknowledgement of a stored pause'
    rescue EltenAPI::LiveSessions::TimeoutError
    end
    assert(boundaries.call == [true], 'First pause was not stored')
    h.broker.deliver(duplicate: true)
    resume = f.snapshot.session
    assert(resume['__round_pause'])
    assert(toggle.call(pause) == :stale_view, 'Retry of the same visible Pause became Resume')
    assert(boundaries.call == [true], 'A stale pause wrote another boundary')
    assert(toggle.call(resume) == :ok, 'A fresh Resume should still work')
    h.broker.deliver(duplicate: true)
    assert(!f.snapshot.session['__round_pause'])
    assert(toggle.call(resume) == :stale_view, 'Retry of a visible Resume attempted to pause again')
    assert(boundaries.call == [true,false], 'Unexpected physical pause/resume boundaries')
  ensure
    runner.close
  end
end
puts 'PASS durable manual pause after lost acknowledgement: repeated intent is rejected; a fresh resume works'
