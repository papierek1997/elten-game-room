require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'

h = DeathmatchClientTest::Harness.new(native: true, players: %w[Alice Bob Carol], viewers: %w[Alice Bob Carol Watcher],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
programs = {}
h.clients.each do |name, client|
  programs[name] = RadarProgramProbe.new
  audio = GameRoomDeathmatch::Audio.new(programs[name])
  audio.load
  client.instance_variable_set(:@audio, audio)
end
begin
  h.advance(100)
  engine = h.clients['Alice'].engine
  engine.players.each_with_index do |p, seat|
    p.x, p.y, p.angle, p.shield_left = 3.0, 14.0 + seat * 3, seat.zero? ? 20.0 : 200.0, 0.0
  end
  radar = ->(name) { programs[name].sounds.any? { |asset, _, sound| asset == 'deathmatch_radar' && sound.playing? } }
  plays = ->(name, asset) { programs[name].sounds.select { |id, _, _| id == asset }.sum { |_, _, sound| sound.plays } }
  h.advance(5)
  assert(radar.call('Alice') && radar.call('Bob'), 'Grounded radar baseline is missing')
  h.surfaces['Bob'].controls[:commands] = ['jump']
  h.advance(5)
  programs.each_key { |name| assert(plays.call(name, 'deathmatch_jump') == 1, "#{name} did not hear exactly one authoritative takeoff") }
  assert(radar.call('Bob'), 'Airborne guest lost its radar')
  assert(radar.call('Alice'), 'Jumping foreground target incorrectly blocked radar acquisition behind it')
  engine.players[2].y = 1.0
  h.advance(3)
  assert(radar.call('Alice'), 'The sole jumping target disappeared from ordinary radar')
  h.advance(18)
  programs.each_key do |name|
    assert(plays.call(name, 'deathmatch_jump') == 1, "#{name} replayed takeoff from repeated snapshots")
    assert(plays.call(name, 'deathmatch_step_20_2') == 1, "#{name} did not hear exactly one landing")
  end
  assert(radar.call('Alice') && radar.call('Bob'), 'Landing did not restore host and guest radar')
  assert(!radar.call('Watcher'), 'Observer acquired a radar target')
  puts 'PASS real Client/EventChannel/Engine/Audio takeoff and landing cues once, airborne radar continuity/pass-through and landing reacquisition'
ensure
  h.close
end
assert(programs.values.all? { |program| program.sounds.all? { |_, _, sound| sound.closed } }, 'Jump audio leaked handles on close')
