require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/engine'

h = DeathmatchClientTest::Harness.new(players: %w[Alice Bob], viewers: %w[Alice Bob Watcher],
  native: true, engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
programs = {}
h.clients.each do |name, client|
  programs[name] = RadarProgramProbe.new
  audio = GameRoomDeathmatch::Audio.new(programs[name], clock: -> { h.now })
  audio.load
  client.instance_variable_set(:@audio, audio)
end
begin
  h.advance(100)
  engine = h.clients['Alice'].engine
  engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4.0, 4.0, 0.0
  engine.players[1].x, engine.players[1].y, engine.players[1].angle = 3.0, 23.0, 180.0
  engine.players.each { |p| p.shield_left = 0.0 }
  h.advance(5)
  radar = ->(name) { programs[name].sounds.reverse.find { |asset, _, sound| asset == 'deathmatch_radar' && !sound.closed }&.last }
  assert(radar.call('Alice').pan < 0 && radar.call('Bob').pan < 0, 'Host or guest lost off-axis opponent direction')
  assert(radar.call('Watcher').nil?, 'Observer allocated a directional radar voice')
  initial = %w[Alice Bob].to_h { |name| [name, radar.call(name).volume] }
  h.surfaces['Bob'].controls[:forward] = 1
  h.advance(20)
  steps = programs['Alice'].sounds.select { |asset, _, sound| asset.start_with?('deathmatch_step') && sound.plays > 0 }.map(&:last)
  assert(!steps.empty?, 'Ordinary network movement did not produce remote steps')
  far_step = steps.last.volume
  h.advance(20)
  assert(steps.any? { |sound| sound.volume > far_step }, 'Approaching guest footsteps did not grow at the host')
  %w[Alice Bob].each do |name|
    assert(radar.call(name).volume > initial[name], "#{name}: approaching radar did not become louder")
    assert(radar.call(name).pan < 0, "#{name}: approach lost lateral radar direction")
  end
  h.surfaces['Bob'].controls[:forward] = 0
  h.advance(4)
  h.surfaces['Alice'].controls[:aim] = 90
  h.advance(1)
  h.surfaces['Alice'].controls[:aim] = 0
  h.advance(20)
  assert(!radar.call('Alice')&.playing?, 'Ordinary turn retained the front asset past the next pulse')
  rear = programs['Alice'].sounds.reverse.find { |asset, _, sound| asset == 'deathmatch_radar_back' && sound.playing? }&.last
  assert(rear && rear.frequency == 48_000, 'Ordinary turn failed to produce a muffled, unpitched near-rear ping')
  engine.players[1].y = 18.0
  h.advance(5)
  assert(!rear.playing?, 'Rear radar remained audible beyond 10 units')
  h.clients['Bob'].detach_view
  h.clients['Bob'].tick
  assert(!radar.call('Bob')&.playing?, 'Detached guest revived directional radar')
ensure
  h.close
end
assert(programs.values.all? { |program| program.sounds.all? { |_, _, sound| sound.closed } }, 'Network spatial audio leaked handles')
puts 'PASS real Client/Channel/EventChannel/Engine/Audio: approaching guest steps, both radar levels and pans, observer, turn and detach'
