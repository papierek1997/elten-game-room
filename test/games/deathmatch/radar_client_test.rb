require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/engine'

h = DeathmatchClientTest::Harness.new(players: %w[Alice Bob Carol], viewers: %w[Alice Bob Carol Watcher],
  native: true, engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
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
  engine.players.each_with_index do |player, seat|
    player.x, player.y, player.angle = 4.0, 4.0 + seat * 4, seat.zero? ? 0.0 : 180.0
    player.shield_left = 0.0
  end
  radar = ->(name) { programs.fetch(name).sounds.find { |asset, _, _| asset == 'deathmatch_target_lock' }&.last }
  h.advance(10)
  %w[Alice Bob Carol].each { |name| assert(radar.call(name).playing?, "#{name} did not acquire a network target") }
  assert(!radar.call('Watcher')&.playing?, 'network observer heard aiming feedback')
  engine.players[1].health = 7
  engine.players[0].kills = 9
  h.surfaces['Alice'].controls[:fire] = true
  h.advance(1)
  h.surfaces['Alice'].controls[:fire] = false
  h.advance(10)
  assert(h.clients['Alice'].context_data['deathmatch_kill'], 'test did not reach pending score commit')
  %w[Alice Bob Carol].each do |name|
    assert(h.clients[name].paused, "#{name} did not pause pending score commit")
    assert(!radar.call(name).playing?, "#{name}: radar kept playing during pending score commit")
    %w[deathmatch_shot deathmatch_death].each do |asset|
      assert(programs[name].sounds.any? { |id, _, sound| id == asset && sound.plays > 0 }, "#{name}: lethal #{asset} was suppressed")
    end
  end
  h.commit_kill
  h.advance(10)
  assert(radar.call('Alice').playing?, 'acknowledged score did not restore aiming at the farther survivor')
  assert(!radar.call('Bob').playing?, 'dead local player resumed radar after score acknowledgement')
  h.clients['Alice'].detach_view
  h.clients['Alice'].tick
  assert(!radar.call('Alice').playing?, 'client detach revived its stale target')
ensure
  h.close
end
assert(programs.values.all? { |program| program.sounds.all? { |_, _, sound| sound.closed } }, 'client close leaked audio handles')
puts 'PASS real Client/EventChannel/Engine/Audio: host and guest targeting, observer/death silence, score-commit pause with lethal effects, resume and detach'
