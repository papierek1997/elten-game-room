require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'

h = DeathmatchClientTest::Harness.new(players: %w[Alice Bob], viewers: %w[Alice Bob Watcher], native: true,
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
programs = {}
h.clients.each do |name, client|
  programs[name] = RadarProgramProbe.new
  audio = GameRoomDeathmatch::Audio.new(programs[name], clock: -> { h.now })
  audio.load
  client.instance_variable_set(:@audio, audio)
end
played = ->(name) do
  programs.fetch(name).sounds.select { |asset, _, sound| asset.start_with?('rtr_rico_') && sound.plays > 0 }
    .flat_map { |asset, _, sound| [asset] * sound.plays }.sort
end
shots = ->(name) { programs.fetch(name).sounds.select { |asset, _, _| asset == 'deathmatch_shot' }.sum { |_, _, sound| sound.plays } }
begin
  h.advance(100)
  engine = h.clients.fetch('Alice').engine
  engine.players[0].x, engine.players[0].y, engine.players[0].angle = 4.0, 4.0, 180.0
  engine.players[1].x, engine.players[1].y, engine.players[1].angle = 7.0, 4.0, 180.0
  engine.players.each { |player| player.shield_left = 0.0 }
  h.advance(8)
  %w[Alice Bob].each_with_index do |shooter, seat|
    h.surfaces.fetch(shooter).controls[:fire] = true
    h.advance(1, seconds: 0.01)
    h.surfaces.fetch(shooter).controls[:fire] = false
    h.advance(12)
    expected = engine.snapshot['fx'].select { |row| row[1] == 'ricochet' }
    assert(expected.length == seat + 1, "#{shooter} command did not create one authoritative impact")
    assert(expected.last[2] == seat && expected.last[3, 2] == [seat.zero? ? 4.0 : 7.0, 0.01], 'Host used the wrong shooter or impact')
    h.clients.each do |name, client|
      assert(h.surfaces.fetch(name).snapshot['fx'] == engine.snapshot['fx'], "#{name} rejected or changed host impact data")
      assert(played.call(name).length == seat + 1, "#{name} missed or duplicated the impact audio")
      assert(shots.call(name) == seat + 1, "#{name} missed or duplicated the shot sharing its ricochet serial")
      assert(played.call(name) == played.call('Alice'), "#{name} chose different ricochet recordings")
    end
    before = programs.keys.to_h { |name| [name, [played.call(name), shots.call(name)]] }
    h.advance(10)
    assert(before == programs.keys.to_h { |name| [name, [played.call(name), shots.call(name)]] }, 'Repeated snapshots replayed shot/impact sounds')
  end
  guest = h.clients.fetch('Bob')
  (1..10).each { |variant| assert(guest.send(:valid_effect_target?, 'ricochet', variant), 'Valid sound index rejected') }
  [nil, 0, 11, -1, 1.0, '1'].each do |variant|
    assert(!guest.send(:valid_effect_target?, 'ricochet', variant), 'Invalid sound index accepted')
  end
  state = Marshal.load(Marshal.dump(engine.snapshot))
  fx = state['fx'].find { |row| row[1] == 'ricochet' }
  fx[3] = Float::NAN
  assert(!guest.send(:valid_snapshot?, state), 'Non-finite impact passed snapshot validation')
  fx[3] = 1000.0
  assert(!guest.send(:valid_snapshot?, state), 'Off-map impact passed snapshot validation')
ensure
  h.close
end
assert(programs.values.all? { |program| program.sounds.all? { |_, _, sound| sound.closed } }, 'Network impacts leaked voices')
puts 'PASS native EventChannel -> host Engine -> replicated impact and actual Audio on host, guest and observer; own/remote command and duplicate snapshots'

h = DeathmatchClientTest::Harness.new(players: ['Alice', 'bot:20:1'], viewers: %w[Alice Watcher], native: true,
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) },
  bot_factory: ->(_seat) { Object.new.tap { |bot| def bot.input(_engine, _dt); {fire: true}; end } })
begin
  h.advance(100)
  engine = h.clients.fetch('Alice').engine
  assert(engine, 'Bot host engine did not start')
  engine.players[0].x, engine.players[0].y = 25.0, 20.0
  engine.players[1].x, engine.players[1].y, engine.players[1].angle = 4.0, 4.0, 180.0
  h.advance(10)
  assert(engine.snapshot['fx'].any? { |row| row[1] == 'ricochet' && row[2] == 1 }, 'Active host bot input did not produce impacts')
ensure
  h.close
end
puts 'PASS active host bot shots use the same authoritative impact path'
