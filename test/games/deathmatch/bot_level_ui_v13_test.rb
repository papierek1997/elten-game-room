require_relative '../../support/axel_pong_doubles_lobby'
require_relative '../../../developer/entry'

f = PongDoublesLobbyTest
app = PongDoublesLobbyApp.new
game = GameRoomGames::Deathmatch.new
options = game.default_options.merge(GameRoomDeathmatch::TestMatch::KEY => GameRoomDeathmatch::TestMatch::DEFAULT_PROFILE)
row = app.lobby.create_table(name: 'Bot levels', game: game.id, owner: 'Alice', game_options: JSON.generate(options)).table
state = app.send(:load_room_state, row, title: 'test')
layout = GameRoomLayout::Screen.new(view_spec: GameRoomLayout::ViewSpec.new,
  user_items: app.send(:room_user_rows, state), phase: :waiting, own_table: true)
GameRoomParticipantMenu.bind(layout, available: -> { [:add_bot] }, game: game) do |action, participant|
  app.send(:change_room_computer, row, action, participant)
end
menu = FakeMenu.new
layout.form.context(menu, false)
add = menu.options.find { |option| option[0] == 'Add a computer' && option[2] == 'o' }
assert(add, 'The real participant menu lost Ctrl+O')
select_level = lambda do |index, cancel: false, &during|
  lambda do |form|
    list = form.fields.first
    assert(form.is_a?(GameRoomUI::Form), 'Level selector bypassed the accessible shared form')
    assert(list.header == 'Computer level' && list.options == [%w[Easy Normal Hard Insane Impossible], 'Training (dodges without attacking)'].flatten, 'Wrong level list')
    assert(list.index == 1, 'Level dialog must initially focus Normal')
    list.index = index unless index.nil?
    during&.call
    (cancel ? form.cancel_button : form.accept_button).trigger(:press)
  end
end
core = app.broker.cores.fetch(row['__live_session_id'])
count = core.entries.length
f.with_forms(select_level.call(0, cancel: true)) { add[3].call }
assert(core.entries.length == count && app.lobby.snapshot_for(row).bots.empty?, 'Escape/cancel wrote a bot')
f.with_forms(select_level.call(nil)) { add[3].call }
room = app.lobby.snapshot_for(row, force: true)
bot = room.bots.last
assert(GameRoomDeathmatch::BotLevels.for_participant(game.options_from_json(room.table['game_options']), bot) == 'normal',
  'Accepting the initial selection did not store Normal')
assert(GameRoomDeathmatch::BotLevels.for_participant({}, bot) == 'hard', 'Legacy unassigned bots lost their Impossible fallback')
app.send(:change_room_computer, row, :remove_bot, bot)
added = []
%w[easy medium hard training].each_with_index do |level, index|
  index += 2
  before = core.entries.count { |entry| entry['packet']['kind'] == 'room_state' }
  f.with_forms(select_level.call(index)) { add[3].call }
  room = app.lobby.snapshot_for(row, force: true)
  bot = room.bots.last
  added << bot
  options = game.options_from_json(room.table['game_options'])
  assert(GameRoomDeathmatch::BotLevels.for_participant(options, bot) == level, 'Chosen level was not stored')
  assert(core.entries.count { |entry| entry['packet']['kind'] == 'room_state' } == before + 1, 'Bot and level were not saved atomically')
  assert(app.notices.last == game.computer_added_announcement(bot, level), 'Added bot level was not announced')
end
app.send(:change_room_computer, row, :remove_bot, added[1])
room = app.lobby.snapshot_for(row)
levels = room.bots.map { |bot| GameRoomDeathmatch::BotLevels.for_participant(game.options_from_json(room.table['game_options']), bot) }
assert(levels == %w[easy hard training], 'Removing a middle bot reassigned another bot level')
f.with_forms(select_level.call(3)) { add[3].call }
room = app.lobby.snapshot_for(row)
options = game.options_from_json(room.table['game_options'])
assert(options['deathmatch_bot_levels'].length == 4, 'Re-add retained orphan level assignments')
assert(room.bots.map { |bot| GameRoomDeathmatch::BotLevels.for_participant(options, bot) } == %w[easy hard training medium], 'Re-add inherited the wrong level')

f.with_forms(lambda do |form|
  map = form.fields.find { |field| field.header == 'Map' }
  map.index = (map.index + 1) % map.options.length
  form.accept_button.trigger(:press)
end) { assert(app.send(:change_table_game_options, row), 'Could not edit an unrelated table option') }
row = app.lobby.snapshot_for(row).table
assert(game.options_from_json(row['game_options'])['deathmatch_bot_levels'] == options['deathmatch_bot_levels'], 'Editing table options discarded levels')
session = app.send(:start_new_game, row)
assert(session && game.options_from_json(session['options'])['deathmatch_bot_levels'] == options['deathmatch_bot_levels'], 'Actual Start lost bot levels')
assert(app.send(:change_room_computer, row, :add_bot, nil).nil?, 'Active match offered the level dialog')

other = PongDoublesLobbyApp.new
other_game = GameRoomGames::Farkle.new
other_row = other.lobby.create_table(name: 'Other game', game: other_game.id, owner: 'Alice').table
f.with_forms { other.send(:change_room_computer, other_row, :add_bot, nil) }
assert(other.lobby.snapshot_for(other_row).bots.length == 1, 'Other games gained a level dialog or lost direct addition')

stale = PongDoublesLobbyApp.new
stale_row = stale.lobby.create_table(name: 'Race', game: game.id, owner: 'Alice').table
f.with_forms(select_level.call(0) do
  stale.lobby.set_game_active(stale_row, true)
end) { stale.send(:change_room_computer, stale_row, :add_bot, nil) }
assert(stale.lobby.snapshot_for(stale_row).bots.empty?, 'A match starting in the dialog still admitted a bot')
puts 'PASS real Ctrl+O/menu dispatch, default Normal, unchanged legacy fallback, cancellation, atomic addition, announcement, removal/re-add, option editing, Start, other games and modal revalidation'
