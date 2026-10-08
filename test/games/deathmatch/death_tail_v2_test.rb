require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/engine'

%w[Alice Bob].each do |victim_name|
  h = DeathmatchClientTest::Harness.new(players: %w[Alice Bob], viewers: %w[Alice Bob],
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
    victim = %w[Alice Bob].index(victim_name)
    killer = 1 - victim
    engine.players.each_with_index do |player, seat|
      player.x, player.y, player.angle = 4.0, 4.0 + seat * 4, seat.zero? ? 0.0 : 180.0
      player.shield_left = 0.0
    end
    engine.players[victim].health = 7
    killer_name = %w[Alice Bob][killer]
    h.surfaces[killer_name].controls[:fire] = true
    h.advance(1)
    h.surfaces[killer_name].controls[:fire] = false
    h.advance(10)
    assert(h.clients['Alice'].context_data['deathmatch_kill'], 'No real kill reached the score commit')
    number = engine.snapshot['fx'].find { |row| row[1] == 'death' && row[2] == victim }.first
    asset_id = GameRoomDeathmatch::CharacterVoices.asset('soldier', 'player', 'death', number)
    death = programs[victim_name].sounds.find { |asset, _, sound| asset == asset_id && sound.playing? }&.last
    assert(death, "#{victim_name}: own death did not start")
    plays, seeks = death.plays, death.seeks
    h.commit_kill
    client = h.clients[victim_name]
    client.attach_view(DeathmatchClientTest::Form.new, DeathmatchClientTest::Surface.new)
    assert(death.playing?, "#{victim_name}: rebuilding the game view cut off own death")
    h.advance(5)
    assert(death.playing? && death.plays == plays && death.seeks == seeks,
      "#{victim_name}: score acknowledgement cut off or restarted own death")
    audio = client.instance_variable_get(:@audio)
    audio.update(engine.snapshot, viewer: victim, paused: true)
    assert(death.playing?, "#{victim_name}: a paused score presentation cut off own death")
    programs[victim_name].enabled = false
    audio.tick
    assert(death.volume.zero?, 'Retained death ignored mute')
    programs[victim_name].enabled = true
    h.replay.finished = true
    client.before_wait(h.replay, victim_name)
    assert(death.playing?, 'Finishing the match cut off the final death')
    client.tick
    assert(death.playing? && death.volume > 0, 'Finished-game audio stopped updating')
    client.detach_view
    assert(!death.playing?, 'Leaving the game retained the death sound')
    client.tick
    assert(!death.playing?, 'A later client tick revived the detached death sound')
  ensure
    h.close
  end
  assert(programs.values.all? { |program| program.sounds.all? { |_, _, sound| sound.closed } }, 'Death sound leaked after close')
end
puts 'PASS own death tail: real host/guest kill, score acknowledgement, view rebind, paused presentation, mute, detach and close'

h = DeathmatchClientTest::Harness.new(players: %w[Alice Bob], viewers: %w[Alice Bob],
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
  engine.players[1].health = 7
  h.surfaces['Alice'].controls[:fire] = true
  h.advance(1)
  h.surfaces['Alice'].controls[:fire] = false
  h.advance(10)
  assert(h.clients['Alice'].context_data['deathmatch_kill'], 'No real kill reached the score commit')
  number = engine.snapshot['fx'].find { |row| row[1] == 'death' && row[2] == 1 }.first
  asset_id = GameRoomDeathmatch::CharacterVoices.asset('soldier', 'player', 'death', number)
  death = programs['Bob'].sounds.find { |asset, _, sound| asset == asset_id && sound.playing? }&.last
  assert(death, 'Guest own death did not start')
  plays, seeks = death.plays, death.seeks
  guest = h.clients['Bob']
  guest_replay = DeathmatchClientTest::Replay.new(h.replay.players.dup, Marshal.load(Marshal.dump(h.replay.state)), false)
  guest.before_wait(guest_replay, 'Bob')
  h.replay.finished = true
  h.clients['Alice'].before_wait(h.replay, 'Alice')
  assert(!guest_replay.finished, 'Guest replay was not independent of the finished host replay')
  h.channels['Bob'].reconnect(reason: 'OwnerChanged')
  guest.tick
  assert(death.playing?, 'Guest transport loss before the finished replay cut off own death')
  assert(death.plays == plays && death.seeks == seeks, 'Guest transport loss restarted own death')
  guest.before_wait(h.replay, 'Bob')
  guest.tick
  assert(death.playing? && death.plays == plays && death.seeks == seeks, 'Guest finished replay cut off or restarted own death')
  guest.detach_view
  assert(!death.playing?, 'Guest leaving the game retained the death sound')
  guest.tick
  assert(!death.playing?, 'A later guest tick revived the detached death sound')
ensure
  h.close
end
assert(programs.values.all? { |program| program.sounds.all? { |_, _, sound| sound.closed } }, 'Guest death sound leaked after close')
puts 'PASS guest own death tail: independent unfinished replay survives native channel reconnect, then detach and close stop it'
