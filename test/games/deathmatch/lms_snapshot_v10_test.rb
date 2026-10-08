require_relative '../../support/deathmatch_lms'
$game_room_test_user = 'Alice'
h = DeathmatchLMSTest::Harness.new(users: %w[Alice Bob Carol])
begin
  2.times { h.hit(0, 1); h.respawn(1) }
  h.advance(10)
  guest = h.clients['Carol']
  assert(guest.snapshot['p'][1][3] > 0, 'Guest must see Bob alive before packet loss')
  old = Marshal.load(Marshal.dump(guest.snapshot))
  h.native_bus.sessions['Alice'].drop = true
  h.hit(0, 1)
  assert(h.replay.state[:lives] == [3, 0, 3], 'Third kill did not eliminate Bob')
  assert(guest.snapshot['p'][1][3] == 0, 'Accepted elimination did not mask stale live audio/radar snapshot')
  assert(old['p'][1][3] > 0, 'Snapshot projection mutated earlier state')
  assert(h.audios['Carol'].updates.last[0]['p'][1][3] == 0, 'Audio still receives eliminated player as alive')
  assert(h.audios['Bob'].updates.any? { |snapshot, _, paused| snapshot['p'][1][3] == 0 && !paused }, 'Eliminated player lost listening while others continue')
  h.native_bus.sessions['Alice'].drop = false
  h.advance(10)
  h.assert_agreement
  puts 'PASS accepted LMS elimination immediately overrides stale live snapshots for input/audio/radar; out player keeps listening'
ensure
  h.close
end
