require_relative '../../support/deathmatch_lms'
require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'
$game_room_test_user = 'Alice'
h = DeathmatchLMSTest::Harness.new(users: %w[Alice Bob Carol], options: {'mode' => 'deathmatch', 'frag_limit' => 0})
begin
  program = RadarProgramProbe.new
  audio = GameRoomDeathmatch::Audio.new(program, clock: -> { h.now })
  audio.load
  h.clients['Alice'].instance_variable_set(:@audio, audio)
  h.hit(0, 2)
  shot_count = -> { program.sounds.select { |asset, _, _| asset.include?('_shot') }.sum { |_, _, sound| sound.plays } }
  shots = shot_count.call
  assert(shots > 0, 'Audio fixture did not render the actual shot')
  h.leave('Bob')
  h.advance(10)
  assert(shot_count.call == shots, 'Seat departure replayed another player old shot')
  h.enter('Bob')
  h.join_game('Bob')
  assert(shot_count.call == shots, 'Seat reuse/reset replayed another player old shot')
ensure
  h.close
end
puts 'PASS production audio keeps effect deduplication across departure, fresh join and reset without replaying other seats old gunfire'
