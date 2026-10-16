require_relative '../../support/axel_pong_doubles_lobby'
require_relative '../../../developer/entry'
require_relative '../../../lib/deathmatch/test_progression'

KEY = GameRoomDeathmatch::TestMatch::KEY
PROFILE = GameRoomDeveloper::SETTINGS_KEY

def fixture(test: true, game_id: 'deathmatch')
  app = PongDoublesLobbyApp.new
  options = app.send(:game_definition, game_id).default_options
  options = options.merge(KEY => GameRoomDeathmatch::TestMatch::DEFAULT_PROFILE) if test
  row = app.lobby.create_table(name: 'Developer editor', game: game_id, owner: 'Alice', game_options: JSON.generate(options)).table
  [app, row]
end

def section(app)
  app.send(:additional_deathmatch_settings_sections, PROFILE => {'main_level' => 999}).first
end

def profile(app, row)
  JSON.parse(app.lobby.snapshot_for(row, force: true).table.fetch('game_options')).fetch(KEY)
end

app, row = fixture
bob = PongDoublesLobbyTest.join(app, row, 'Bob')
$developer_mode = false
editor = section(app)
assert(editor && editor.fields[0].index == 0, 'Editor used local future-table preferences instead of the existing table')
editor.fields[0].index, editor.fields[1].index, editor.fields[2].checked = 49, 74, true
assert(profile(app, row)['main_level'] == 1, 'Editing without Save mutated the table')
assert(editor.apply, 'Host could not save a waiting test table')
assert(profile(app, row).values_at('main_level', 'seasonal_level', 'unlock_professions') == [50, 75, true], 'Current table kept its creation-time profile')
session = app.send(:start_new_game, row)
assert(session, 'Match could not start after profile edit')
snapshot = PongDoublesLobbyTest.as_user('Bob') { bob.session_for_table(row, force: true) }
assert(JSON.parse(snapshot['options'])[KEY] == profile(app, row), 'Other participant received a different test profile')
simulator = GameRoomDeathmatch::TestProgression.new(JSON.parse(snapshot['options'])[KEY])
assert(simulator.profile('Bob')[:main][:level] == 50 && simulator.profile('Bob')[:seasonal][:level] == 75 && simulator.unlock_professions?, 'New match did not use edited levels')
assert(section(app).nil?, 'Developer editor visible during a match')
assert(!editor.apply, 'An editor from before Start changed the active match')
assert(app.transport.abort_game(session), 'Cannot end the test match')
editor = section(app)
assert(editor, 'Editor did not return after the match ended')
editor.fields[0].index = 24
assert(editor.apply, 'Could not change the next match profile')
rematch = app.send(:start_new_game, row)
assert(rematch && rematch['__id'] != session['__id'] && JSON.parse(rematch['options'])[KEY]['main_level'] == 25, 'Rematch ignored the new test level')
# Complete a match through real persisted score records as well as Abort above.
events = (1..10).map { |id| {'action' => 'dm_kill', 'value' => "#{id}:0:1"} }
app.games.append_events(session: rematch, sequence: 0, events: events, actor: 'Alice')
state = app.send(:load_room_state, row, title: 'test', force: true)
assert(state.finished?, 'Fixture score records did not finish the match')
app.lobby.set_game_active(row, false)
assert(section(app), 'Natural completion did not restore the developer editor')

app, row = fixture
PongDoublesLobbyTest.join(app, row, 'Bob')
assert(PongDoublesLobbyTest.as_user('Bob') { section(app) }.nil?, 'Guest received the host-only editor')
PongDoublesLobbyTest.join(app, row, 'Carol', observer: true)
assert(PongDoublesLobbyTest.as_user('Carol') { section(app) }.nil?, 'Observer received the editor')
editor = section(app)
old = app.lobby.snapshot_for(row).table['game_options']
options = JSON.parse(old)
options[KEY]['main_level'] = 20
assert(app.transport.change_game_options(table: row, options: JSON.generate(options), expected_options: old, expected_session_id: 0), 'Race fixture could not update options')
editor.fields[0].index = 99
assert(!editor.apply && profile(app, row)['main_level'] == 20, 'Stale editor overwrote a newer table edit')

app, row = fixture
PongDoublesLobbyTest.join(app, row, 'Bob')
editor = section(app)
native = app.broker.cores.fetch(row['__live_session_id']).views.find { |view| view.user == 'Alice' }
native.transfer_ownership(native.participants.find { |person| person.user == 'Bob' })
assert(!editor.apply, 'Former host saved a developer profile')

[fixture(test: false), fixture(test: false, game_id: 'uno')].each do |other, _row|
  assert(section(other).nil?, 'Developer editor leaked into ordinary tables or another game')
end
assert(section(PongDoublesLobbyApp.new).nil?, 'Developer editor visible without a table')
puts 'PASS shared test levels after table creation and before rematch; guest agreement; active/guest/observer/ordinary/no-table gates; stale options and host-transfer rejection'
