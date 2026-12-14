require_relative '../../support/pong_audio'
require_relative '../../../lib/axel_pong/peer_engine'

# A 120 ms return can also make the *following* return late on the other
# machine. Exercise both ends, including the lowest and highest speeds.
[0, 1].each do |owner|
  [1, 4, 7].each do |level|
    remote = 1 - owner
    outgoing, defender = [owner, remote].map do |seat|
      GameRoomPong::PeerEngine.new(level: level, side: seat, authority: seat.zero?,
        guest: 1, first_server: owner, automatic: true, rng: Random.new(37))
    end
    assert(outgoing.strike(owner, aim: 1), 'serve failed')
    assert(defender.apply_return(outgoing.take_transition), 'serve not accepted')
    speed = defender.ball.fetch('speed')
    steps = 0
    while defender.turn == 1
      defender.move_to(remote, defender.ball['x'], silent: true)
      defender.step([{}, {}])
      outgoing.step([{}, {}])
      steps += 1
      assert(steps < 400, 'no contact')
      if defender.turn == 1
        assert((defender.distance_to(remote) - (20 - speed * steps)).abs < 1e-8, 'defence clock changed')
        assert((defender.ball['x'] - outgoing.ball['x']).abs < 1e-8, 'outgoing prediction drifted')
      end
    end
    event = defender.take_transition
    assert(event['action'] == 'hit', 'automatic contact failed')
    last = outgoing.distance_to(remote)
    levels = []
    while steps < (20 / speed).ceil + 9
      outgoing.step([{}, {}])
      next_depth = outgoing.distance_to(remote)
      assert(next_depth > 0 && next_depth < last, 'stopped before the return arrived')
      levels << 1.0 - (20 - next_depth) * 0.04
      last = next_depth
      steps += 1
    end
    # Near the line a strictly decreasing distance alone can still sound
    # stationary. Compare relative flight gain across three steps (48 ms).
    if level >= 4
      levels.each_cons(4) do |window|
        assert(20 * Math.log10(window.first / window.last) > 0.2, 'nearly flat depth cue while awaiting a hit')
      end
    end
    assert(outgoing.turn == 1 && !outgoing.goal && !outgoing.take_transition, 'invented a remote action')
    assert(outgoing.apply_return(event), 'legitimate delayed return rejected')
    assert(outgoing.distance_to(owner) == 20.0, 'cut time to defend after a delayed return')
    12.times do
      outgoing.step([{}, {}])
      assert((outgoing.distance_to(owner) - (20 - event['ball']['speed'] * (_1 + 1))).abs < 1e-8,
        'caught up by speeding up the incoming ball')
    end
  end
end
puts 'PASS Pong: bounded remote projection and full defence time after jitter'
