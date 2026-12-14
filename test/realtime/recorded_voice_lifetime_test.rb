require_relative '../support/pong_audio'
require_relative '../../lib/audio_ball/point_audio'

[GameRoomPong::Audio, GameRoomAudioBall::PointAudio].each do |family|
  now, queries, pauses = 0.0, 0, 0
  program = PongAudioProgram.new
  program.define_singleton_method(:create_sound_from_asset) do |name, loop:, sample: false|
    sound = super(name, loop: loop, sample: sample)
    sound.define_singleton_method(:length) { 0.25 }
    sound.define_singleton_method(:play) { super(); @until = now + length unless loop }
    sound.define_singleton_method(:playing?) { queries += 1; super() && (!@until || now < @until) }
    sound.define_singleton_method(:finished?) { !playing? }
    sound.define_singleton_method(:pause) { pauses += 1; super() }
    sound
  end
  audio = family.new(program, clock: -> { now }, rng: Random.new(5))
  audio.load
  10.times do |index|
    audio.point([index + 1, 0], viewer: 0, winner: 0)
    70.times { now += 0.1; audio.tick }
    assert(!audio.announcement_pending?, 'score never ended')
  end
  queries = 0
  120.times { now += 0.016; audio.tick }
  assert(queries.zero?, 'completed audio is still polled every frame')
  audio.point([11, 0], viewer: 0, winner: 0)
  assert(audio.announcement_pending?, 'retired voices were not reusable next point')
  if family == GameRoomPong::Audio
    engine = GameRoomPong::Engine.new
    engine.strike(0)
    audio.update(engine.snapshot, viewer: 0, paused: false)
    program.enabled = false
    audio.tick
    assert(program.managed.none?(&:playing?), 'mute left some voices playing')
    pauses = 0
    120.times { audio.tick }
    assert(pauses.zero?, 'idle mute paused native channels every frame')
    program.enabled = true
    audio.update(engine.snapshot, viewer: 0, paused: false)
    assert(program.sounds.fetch('pong_ball').playing?, 'ball did not return after mute')
    program.enabled = false
    audio.tick
    assert(!program.sounds.fetch('pong_ball').playing?, 'second mute requires an intervening tick')
  end
  audio.close
end
puts 'PASS finished score effects are not polled, mute settles once, voices and spatial ball resume normally'
