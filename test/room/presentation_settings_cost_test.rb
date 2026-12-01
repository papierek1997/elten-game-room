require_relative '../support/settings_widget'

app = EltenGameRoom.allocate
levels = {'all' => 80, 'game' => 50, 'chat' => 0}
EltenGameRoom.remember_settings({'sound_volumes' => levels, 'lobby_games' => ['uno'], 'announce_player_joined' => false})
snapshot = app.send(:game_room_settings)
calls = []
trace = TracePoint.new(:call) do |ev|
  calls << ev.method_id if ev.self.equal?(EltenGameRoom::GAME_REGISTRY) && [:ids, :build].include?(ev.method_id)
  calls << :normalize if ev.self.equal?(GameRoomPreferences) && ev.method_id == :normalize
end
trace.enable do
  16.times do
    assert(app.send(:game_room_sound_enabled?, 'roll') && !app.send(:game_room_sound_enabled?, 'chatmsg'), 'Sound switch changed')
    assert(app.send(:game_room_sound_volume, 'roll') == 0.4, 'Game/master gain was not combined')
    assert(app.send(:lobby_announcement_enabled?, :created, 'uno', snapshot), 'UNO opt-in lost')
    assert(!app.send(:lobby_announcement_enabled?, :joined, 'uno', snapshot), 'Disabled join was spoken')
    assert(!app.send(:lobby_announcement_enabled?, :created, 'chess', snapshot), 'Wrong game spoken')
  end
end
assert(calls.empty?, "Reading volume or a lobby switch rebuilt games or settings: #{calls.tally}")
puts 'PASS repeated cue and lobby checks use the already-published settings'
