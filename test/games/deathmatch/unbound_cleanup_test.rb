require_relative '../../support/deathmatch_client'

game = GameRoomGames::Deathmatch.new
audio = DeathmatchClientTest::Audio.new
client = GameRoomDeathmatch::Client.new(Object.new, game, audio: audio)
assert(client.host? == false, 'An unbound client claims host authority')
client.close
assert(audio.closed, 'Unbound cleanup skipped audio disposal')
client.close
assert(client.context_data.empty?, 'Closed unbound client retained actionable context')
puts 'PASS Deathmatch client can close twice before binding a table'

audio = DeathmatchClientTest::Audio.new
client = GameRoomDeathmatch::Client.new(Object.new, game, audio: audio,
  channel_factory: ->(**_args) { raise IOError, 'fixture connection failure' })
begin
  client.bind_screen(session_id: 1, table_id: 1, owner: 'Alice', viewer: 'Bob', members: -> { %w[Alice Bob] })
  raise 'Fixture did not reject channel creation'
rescue IOError => error
  assert(error.message == 'fixture connection failure', 'Cleanup test lost the original exception')
ensure
  client.close
end
assert(audio.closed, 'Partial bind failure leaked the audio client')
puts 'PASS Deathmatch cleanup after channel construction fails preserves the original error'
