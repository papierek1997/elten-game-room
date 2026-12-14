require_relative '../../support/pong_audio'

# Reconciliation may cross the centre line. Do not stay on the wrong side
# or jump directly to the far end of the square-root curve.
[0, 1].each do |viewer|
  program = PongAudioProgram.new
  now = 0.0
  audio = GameRoomPong::Audio.new(program, clock: -> { now })
  audio.load
  state = GameRoomPong::Engine.new.snapshot
  state['tick'] = 40
  state['p'][viewer] = 5
  ball = state['b']
  away = viewer.zero? ? 1 : -1
  far = viewer.zero? ? 20.0 : 0.0
  ball.merge!('x' => 5.08, 'y' => far - away * 0.3, 'dy' => away)
  audio.update(state, viewer: viewer, paused: false)
  voice = program.sounds.fetch('pong_ball')
  initial_pan = voice.pan
  ball.merge!('x' => 4.64, 'y' => far, 'dy' => -away)
  state['fx'] = [[1, 'hit', 1 - viewer, 4.64, far]]
  audio.feedback(state, viewer: viewer, paused: false)
  assert(voice.pan < 0 && (voice.pan - initial_pan).abs < 0.09, 'wrong side or stereo jump at contact')
  contact_pan = voice.pan
  audio.update(state, viewer: viewer, paused: false)
  assert((voice.pan - contact_pan).abs < 1e-8, 'same-frame update lost the correction')
  positions = 3.times.map do
    now += GameRoomPong::Engine::STEP
    state['tick'] += 1
    ball['y'] -= away * 0.4
    ball['x'] -= 0.1
    audio.update(state, viewer: viewer, paused: false)
    voice.pan
  end
  assert([initial_pan, *positions].each_cons(2).all? { |a,b| b < a }, 'flight stalled after the impact')
  reference = voice.pan
  audio.reset
  state['fx'] = []
  audio.update(state, viewer: viewer, paused: false)
  assert(voice.pan == reference, 'position not exact after three steps')
  # Observed near the centre with no disagreement at all about the point
  # of impact: the very first step of a sharp diagonal crossed the paddle.
  audio.reset
  now = 1.0
  state['tick'] = 504
  ball.merge!('x' => 5.06446, 'y' => far - away * 1.98436, 'dy' => away)
  audio.update(state, viewer: viewer, paused: false)
  before = voice.pan
  ball.merge!('y' => far, 'dy' => -away)
  state['fx'] = [[2, 'hit', 1 - viewer, 5.064, far]]
  audio.feedback(state, viewer: viewer, paused: false)
  state['tick'] += 1
  now += 0.002
  ball.merge!('x' => 4.73638, 'y' => far - away * 0.66255)
  audio.update(state, viewer: viewer, paused: false)
  assert(voice.pan < 0 && voice.pan > -0.08, 'first diagonal step stalled on the wrong side or jumped')
  first_pan = voice.pan
  # Two physics steps can land in the same 12 ms mixer buffer.
  now += 0.010
  state['tick'] += 1
  ball.merge!('x' => 4.41, 'y' => far - away * 1.3251)
  audio.update(state, viewer: viewer, paused: false)
  assert(voice.pan < first_pan && (voice.pan - first_pan).abs < 0.10, 'second step stalled or jumped')
  assert((voice.pan - before).abs < 0.20, 'two steps crossed the full stereo gap in one buffer')
  state['p'][viewer] = 4
  audio.update(state, viewer: viewer, paused: false)
  moved = voice.pan
  audio.reset
  state['fx'] = []
  audio.update(state, viewer: viewer, paused: false)
  assert(moved > 0 && moved == voice.pan, 'listener movement was smoothed along with the ball')
  # A measured crossing during a return, with the listener standing still.
  # The defender's X is rounded in the cue, but not in the snapshot.
  audio.reset
  state['p'][viewer] = 6.0
  ball.merge!('x' => 6.18, 'y' => far - away * 0.4, 'dy' => away)
  audio.update(state, viewer: viewer, paused: false)
  ball.merge!('x' => 6.17988, 'y' => far, 'dy' => -away)
  state['fx'] = [[3, 'hit', 1 - viewer, 6.18, far]]
  audio.feedback(state, viewer: viewer, paused: false)
  now += 0.01077
  state['tick'] += 1
  ball['x'] = 5.92881
  audio.update(state, viewer: viewer, paused: false)
  assert(voice.pan < 0, 'real diagonal crossed the paddle while the audio stayed behind')
  state['p'][viewer] = ball['x']
  audio.update(state, viewer: viewer, paused: false)
  assert(voice.pan.zero?, 'predicted error moved a centred ball off the paddle')
  audio.close
end
puts 'PASS Pong: participant perspective, uninterrupted remote return and exact position after three steps'
