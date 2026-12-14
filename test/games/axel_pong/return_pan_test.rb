require_relative '../../support/pong_audio'

# Build 285 positions the rolling voice directly relative to the listener.
# Check the rendered pan as well as which side is heard at the contact.
[0, 1].each do |viewer|
  program = PongAudioProgram.new
  audio = GameRoomPong::Audio.new(program, clock: -> { 1.0 })
  audio.load
  state = GameRoomPong::Engine.new.snapshot
  state['tick'] = 40
  state['p'][viewer] = 5
  ball = state['b']
  away = viewer.zero? ? 1 : -1
  far = viewer.zero? ? 20.0 : 0.0
  ball.merge!('x' => 5.25, 'y' => far - away * 0.3, 'dy' => away)
  audio.update(state, viewer: viewer, paused: false)
  voice = program.sounds.fetch('pong_ball')
  check_pan = lambda do |pan|
    expected = pan.negative? ? (1 + pan)**1.4 - 1 : 1 - (1 - pan)**1.4
    assert((voice.pan - expected).abs < 1e-8, "viewer #{viewer}: expected #{expected}, got #{voice.pan}")
  end
  check_pan.call(0.10)
  ball.merge!('x' => 4.75, 'y' => far, 'dy' => -away)
  state['fx'] = [[1, 'hit', 1 - viewer, 4.75, far]]
  audio.feedback(state, viewer: viewer, paused: false)
  check_pan.call(-0.10)
  audio.update(state, viewer: viewer, paused: false)
  check_pan.call(-0.10)
  [[4.65, -0.11], [4.41, -0.15], [2.4, -0.32], [2.385, -0.32]].each do |x, pan|
    state['tick'] += 1
    ball['y'] -= away * 0.4
    ball['x'] = x
    audio.update(state, viewer: viewer, paused: false)
    check_pan.call(pan)
  end
  state['p'][viewer] = ball['x']
  audio.update(state, viewer: viewer, paused: false)
  check_pan.call(0)
  audio.close
end
puts 'PASS Pong: immediate return pan, whole percentages and local paddle perspective'
