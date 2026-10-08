require_relative '../../support/deathmatch_arrow_audio'

def assert(value, message)
  raise message unless value
end

def test_alignment(kind, eta)
  timeline = DeathmatchArrowAudioTest::Timeline.new
  program, audio = timeline.program, timeline.audio
  row = [1, 0, 11, 10, kind, eta, 0]
  timeline.update(row)
  asset = GameRoomDeathmatch::Professions::SOUNDS.fetch(:arrow_flight)
  wall_asset = GameRoomDeathmatch::Professions::SOUNDS.fetch(:arrow_wall)
  assert(program.sounds.none? { |id, _, _| id == wall_asset }, 'A missing arrow used the wall sound in flight')
  sound = program.sounds.find { |id, _, _| id == asset }&.last
  duration = GameRoomDeathmatch::ProjectileAudio::ARROW_FLIGHT_DURATION
  assert(sound && sound.playing? && (sound.position - [duration - eta, 0].max).abs < 1e-8, 'Flight did not start at release with the arrival-aligned offset')
  assert(sound.pan > 0 && sound.frequency == 48_000, 'Moving arrow lost position or changed playback rate')
  plays = sound.plays
  timeline.update(row)
  assert(sound.plays == plays, 'Duplicate snapshot restarted flight')
  timeline.now = eta + 0.01
  audio.tick
  assert(!sound.playing?, 'Unconfirmed collision played a phantom impact')
  row = [1, 0, 12, 10, kind, 0.0, 1]
  timeline.update(row)
  asset = kind == 2 ? wall_asset : GameRoomDeathmatch::Professions::SOUNDS.fetch(:arrow_flight_hit)
  impact = program.sounds.find { |id, _, _| id == asset }&.last
  assert(impact && impact.position == GameRoomDeathmatch::ProjectileAudio::ARROW_IMPACTS.fetch(kind) && impact.playing?, 'Authoritative arrival missed its impact')
  assert(!sound.closed && sound.events.none? { |event| event[:action] == :pause }, 'Impact interrupted the independent flight voice')
  3.times { timeline.update(row) }
  assert(impact.plays == 1, 'Impact duplicated')
  audio.silence
  assert(!impact.playing? && !sound.playing?, 'Silence left arrow audio running')
  timeline.update(nil)
  timeline.update(row)
  assert(impact.plays == 1 && program.sounds.count { |id, _, _| id == asset } == 1, 'Expired/reordered snapshot replayed impact')
  audio.close
  assert(impact.closed && sound.closed && program.managed.all?(&:closed), 'Projectile voice leak')
end

test_alignment(1, 0.25)
test_alignment(1, 40.0 / 30)
test_alignment(2, 0.1)
test_alignment(2, 0.8)
test_alignment(2, 40.0 / 30)
puts 'PASS immediate independent flight, confirmed hit/wall arrival, spatial pan, no premature impact, deduplication and cleanup'
