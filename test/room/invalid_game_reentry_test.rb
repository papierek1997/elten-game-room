require_relative '../support/room_interface'

row = {"__id"=>7, "owner"=>"Alice", "game"=>"four_in_a_row", "game_options"=>"{}"}
room = LobbyRepository::TableSnapshot.new(table: row, members: %w[Alice Bob], bots: [])
game = GameRoomGames::FourInARow.new
repo = InterfaceGameRepository.new
session = {"__id"=>1, "game"=>game.id, "options"=>'{"bot_delay":6}'}
problem = game.validation_error(game.options_from_json(session['options']), recorded: true)
assert(problem, 'Invalid fixture')
state = GameRoomLifecycle::State.new(room: room, game_snapshot: Struct.new(:session).new(session), game: game,
  replay: game.replay(session, [], repo), players: %w[Alice Bob])
app = EltenGameRoom.allocate
app.instance_variable_set(:@lobby, LobbyRepository.allocate)
app.instance_variable_set(:@games, repo)
app.instance_variable_set(:@transport, Object.new)
app.define_singleton_method(:room_membership_tracker) { |_| Object.new.tap { |t| t.define_singleton_method(:observe) { |_| [] } } }
app.define_singleton_method(:play_game_sounds) { |_| }
app.define_singleton_method(:announce_new_table_activity) { |_, after_id:| after_id }
app.define_singleton_method(:room_history_items) { |*| [] }
app.define_singleton_method(:table_header) { |_| 'Users' }
reads, actions, departures, alerts = 0, [], 0, []
app.define_singleton_method(:load_room_state) do |*args, **keys|
  reads += 1
  raise 'Invalid settings cause an automatic retry loop' if reads > actions.length + 1
  state
end
app.define_singleton_method(:alert) { |message| alerts << message }
app.define_singleton_method(:leave_table_from_screen) { |_| departures += 1; departures == 2 }
Form.driver = lambda do |form|
  list = form.fields.first
  assert(list.header == problem && list.options.last == 'Leave table', 'Problem or exit missing')
  list.index = actions.empty? ? 0 : 1
  actions << list.index
  form.accept_button.trigger(:press)
end
app.send(:run_table_screen, row)
assert([reads, actions, departures, alerts] == [3,[0,1,1],2,[]], 'Did not retain control of the table')
puts 'PASS unavailable game waits for explicit retry or guarded departure'
