require_relative '../../support/native_room_harness'
require_relative '../../../games/deathmatch'

game = GameRoomGames::Deathmatch.new
h = NativeRoomHarness.new(game: game, users: %w[Alice Bob])
levels = {'en01' => 'easy', 'en02' => 'training'}
options = game.default_options.merge('deathmatch_bot_levels' => levels)
h.as('Alice') do
  h.transports['Alice'].update_room(h.table,
    {'bot_count' => 2, 'bot_names' => ['en01', 'en02'], 'game_options' => JSON.generate(options)}, actor: 'Alice')
end
h.users.each do |user|
  row = h.transports[user].room_snapshot(h.table, force: true)[:table]
  assert(JSON.parse(row['game_options']) == options, 'Existing room transport rejected the game-owned bot levels')
end
h.instance_variable_set(:@options, options)
h.start
h.add_client('Carol')
assert(h.join('Carol'), 'Late reader could not rejoin the checkpoint')
row = h.transports['Carol'].room_snapshot(h.table, force: true)[:table]
assert(JSON.parse(row['game_options']) == options, 'Room checkpoint lost game-owned bot levels')
puts 'PROBE existing validator, room_state, game_started and trimmed checkpoint preserve bot levels without protocol changes'
assert(game.options_from_json(h.session['options'])['deathmatch_bot_levels'] == levels,
  'Deathmatch normalization discarded the persisted bot levels')
h.users.each do |user|
  assert(h.replay(user).state[:options]['deathmatch_bot_levels'] == levels, 'Replay discarded bot levels')
end
puts 'PASS Deathmatch bot levels survive native room, session, late join and replay'
