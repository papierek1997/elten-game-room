require_relative '../support/recordings'

document = RecordingTest.document
document['metadata']['duration_ms'] = 15_000
GameRoomRecordings::Player::SPEEDS.each do |speed|
  [50, 60, 144, 240].each do |frequency|
    now, audio = 0.0, []
    player = GameRoomRecordings::Player.new(document, renderer: ->(clock) { RecordingTest::Audio.new(audio, clock) }, clock: -> { now })
    begin
      player.speed = speed
      player.play
      (1..3 * frequency).each { |frame| now = frame.to_f / frequency; player.tick }
      raise "Playback drift: #{speed} at #{frequency} Hz: #{player.position}" unless player.position == (3000 * speed).round
      player.pause
      now += 10
      player.seek(1200)
      player.play
      now += 0.2
      player.speed = 2.0
      now += 0.1
      raise 'Pause, seek or speed change reused an old clock anchor' unless player.tick == 1400 + (200 * speed).round
    ensure
      player.close
    end
  end
end
puts 'PASS replay speed independent of update frequency; pause, seek and tempo reanchor correctly'
