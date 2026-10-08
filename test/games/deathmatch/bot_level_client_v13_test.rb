require_relative '../../support/deathmatch_client'
require_relative '../../../lib/deathmatch/bot'

f = DeathmatchClientTest
game = GameRoomGames::Deathmatch.new
players = ['Alice', 'bot:20:1:en01', 'bot:20:2:en02', 'bot:20:3', 'bot:20:4:en04']
options = game.normalize_options('deathmatch_bot_levels' => {'en01' => 'easy', 'en02' => 'medium', 'en04' => 'invalid'})
replay = f::Replay.new(players, {options: options, scores: [0] * 5, deaths: [0] * 5, kill_sequence: 0,
  active: [true] * 5, seat_resets: {}, seat_revision: 0, owner: 'Watcher'}, false)
channels = {}
now = 0.0
build = lambda do |viewer|
  client = GameRoomDeathmatch::Client.new(Object.new, game, clock: -> { now }, audio: f::Audio.new,
    channel_factory: ->(**args) { f::Channel.new(channels, **args) })
  client.bind_screen(session_id: 300, table_id: 20, owner: 'Watcher', viewer: viewer, members: -> { %w[Alice Watcher] })
  client.start
  client.before_wait(replay, viewer)
  client
end
owner = build.call('Watcher')
guest = build.call('Alice')
bots = owner.instance_variable_get(:@bots)
assert(bots.transform_values(&:level) == {1 => 'easy', 2 => 'medium', 3 => 'hard', 4 => 'hard'}, 'Production factory ignored stored/default levels')
assert(guest.engine.nil?, 'Guest simulated bot physics instead of following the owner')
owner.attach_view(f::Form.new, f::Surface.new)
50.times { now += 0.02; owner.frame; guest.frame }
replacement = owner.send(:build_bot, 1).instance_variable_get(:@random)
fresh = owner.send(:build_bot, 1).instance_variable_get(:@random)
assert(replacement.rand == fresh.rand, 'Match/seat seed changed across re-creation')
replay.players[0] = 'bot:20:5'
replay.state[:seat_revision] += 1
owner.before_wait(replay, 'Watcher')
assert(owner.instance_variable_get(:@bots)[0].level == 'hard', 'Automatic unnamed replacement did not default to Hard')
replay.state[:active][1] = false
replay.state[:seat_revision] += 1
owner.before_wait(replay, 'Watcher')
assert(!owner.instance_variable_get(:@bots).key?(1), 'Inactive bot retained a running controller')
owner.close
guest.close

key = 'deathmatch_bot_levels'
[[], nil, 'easy', 1, {'en99' => 'easy'}, {'en01' => []}].each do |invalid|
  normalized = game.normalize_options(key => invalid)
  assert(normalized[key] == {}, 'Malformed bot levels escaped normalization')
end
assert(GameRoomDeathmatch::BotLevels.for_participant({}, 'bot:20:1:en01') == 'hard', 'Old named bots stopped defaulting to Hard')
puts 'PASS actual production client factory, observer-owner, guest authority, deterministic recreation, automatic replacement, seat cleanup and malformed/legacy options'
