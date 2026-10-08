require_relative '../../support/deathmatch_arrow_audio'

def assert(value, message)
  raise message unless value
end

timeline = DeathmatchArrowAudioTest::Timeline.new
timeline.update([1, 0, 10, 10, 2, (35.0 / 30).round(3), 0])
assert(timeline.program.arrows.any?(&:playing?), 'Wall shot at 35 units has no flight voice at release')
timeline.audio.close
puts 'PASS flight starts at release for a distant wall shot'

[[2, 5], [2, 15], [2, 35], [1, 10], [0, 40]].each do |kind, distance|
  timeline = DeathmatchArrowAudioTest::Timeline.new
  duration = distance / 30.0
  (0..(duration * 60).ceil + 6).each do |frame|
    timeline.now = frame / 60.0
    done = timeline.now >= duration
    row = [1, 0, 10 + [timeline.now * 30, distance].min, 10, kind,
      [duration - timeline.now, 0].max.round(3), done ? 1 : 0]
    timeline.update(row)
    flight = timeline.program.arrows.find { |voice| voice.asset == 'deathmatch_arrow_flight' }
    assert(flight && flight.plays == 1, "Missing/restarted flight at frame #{frame}, distance #{distance}")
    assert(flight.events.none? { |event| [:pause, :close].include?(event[:action]) }, 'Collision cut the flight')
    assert(flight.pan > 0, 'Flight stopped following the arrow') if frame > 0
    impact = timeline.program.arrows.reject { |voice| voice.equal?(flight) }
    expected = done && kind > 0 ? 1 : 0
    assert(impact.length == expected, 'Impact played before confirmation, duplicated or played on range expiry')
    if expected == 1
      asset = kind == 2 ? 'deathmatch_arrow_wall' : 'deathmatch_arrow_flight_hit'
      assert(impact.first.asset == asset && impact.first.plays == 1, 'Wrong or repeated collision sound')
    end
  end
  timeline.audio.close
  assert(timeline.program.managed.all?(&:closed), 'Timeline leaked a voice')
end
puts 'PASS 60 Hz timelines: walls at 5/15/35 units, player at 10 units and expiry at 40 units'

timeline = DeathmatchArrowAudioTest::Timeline.new
timeline.update([1, 0, 10, 10, 2, 0.02, 0])
flight = timeline.program.arrows.first
assert((flight.position - 0.15).abs < 1e-8 && flight.playing?, 'Very near wall skipped the flight')
timeline.now = 0.02
timeline.update([1, 0, 10, 10.6, 2, 0, 1])
assert(flight.events.none? { |event| [:pause, :close].include?(event[:action]) }, 'Very near impact cut flight')
timeline.audio.close

timeline = DeathmatchArrowAudioTest::Timeline.new
timeline.update([1, 0, 10, 10, 2, 1.0, 0])
flight = timeline.program.arrows.first
timeline.now = 0.04
timeline.update([1, 0, 10, 11.2, 1, 0.06, 0])
assert((flight.position - 0.11).abs < 1e-8, 'Earlier moving target left the flight lagging behind')
timeline.now = 0.05
timeline.update([1, 0, 10, 11.5, 2, 1.0, 0])
assert(flight.plays == 2, 'Later moving target restarted or extended flight')
timeline.now = 0.1
timeline.update([1, 0, 10, 13, 1, 0, 1])
assert(timeline.program.arrows.none? { |voice| voice.asset == 'deathmatch_arrow_wall' }, 'Changed target retained wall sound')
timeline.audio.close

timeline = DeathmatchArrowAudioTest::Timeline.new
row = [1, 0, 10, 10, 2, 1.0, 0]
timeline.update(row)
flight = timeline.program.arrows.first
timeline.now = 0.04
timeline.update(row, paused: true)
timeline.now = 0.06
timeline.update(row)
assert((flight.position - 0.06).abs < 1e-8 && flight.plays == 2, 'Unpause did not resume the elapsed flight segment')
timeline.update(row, paused: true)
timeline.now = 2
timeline.update(row)
assert(flight.plays == 2 && !flight.playing?, 'Unpause replayed an expired flight')
timeline.audio.reset
timeline.update([1, 0, 10, 20, 2, 0, 1])
assert(timeline.program.arrows.length == 1, 'Joining a completed shot played stale audio')
timeline.audio.close
puts 'PASS close wall, moving-target ETA/type changes, pause/resume, stale done snapshot and reset'
