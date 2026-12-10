require_relative '../support/background_help_native'
require_relative '../support/native_live_sessions'

class Program
  def self.server_app(**); end
  def self.read_json(_path, default:); default; end
end
require_relative '../../__app'

class TableReturnTestApp < EltenGameRoom
  attr_reader :lobby, :transport, :shown, :notices

  def initialize(broker)
    services = ProgramDouble.new(broker.endpoint('Alice'))
    @transport = GameRoomTransport.new(services)
    @lobby = LobbyRepository.new(services, transport: @transport)
    @shown, @notices = [], []
  end

  def default_table_name; 'Test table'; end
  def run_network_task(*, **); yield; end
  def activate_table_transport(_); end
  def show_table_screen(table); @shown << table['__live_session_id']; end
  def alert(text); @notices << text; end
  def play_game_sound(*); end
  def speech_wait; end
end

class TableReturnChoiceKeys < BackgroundHelpNativeDriver
  attr_reader :visible

  def initialize(keys, before_input = nil)
    super()
    @keys, @before_input = keys, before_input
  end

  def tick(form)
    if form.is_a?(GameRoomUI::Form) && form.instance_variable_get(:@wait) && root.nil?
      self.root = form
      list = form.fields.first
      @visible = [list.header, list.options, list.index]
      @before_input&.call
    end
    super
  end
end

$game_room_test_user = 'Alice'
Session.token = 'original-test-visit'
broker = NativeLiveSessionsBroker.new
app = TableReturnTestApp.new(broker)
game = GameRoomGames::TicTacToe.new
configuration = {game_options: game.default_options, private_table: true}

original = app.lobby.create_table(name: 'Hidden table', game: game.id, owner: 'Alice', private_table: true).table
token = app.transport.membership_token(original)
context = ['You are already at another table.', ['Return to the table', 'Cancel'], 1]

def choose_on_create(app, game, configuration, keys, before_input = nil)
  EltenAPI::KeyboardState.reset
  $native_tutorial_driver = TableReturnChoiceKeys.new(keys, before_input)
  SpeechOutput.reset
  app.send(:create_configured_table, game, configuration)
  $native_tutorial_driver.visible
end

[[[13]], [[27]]].each do |keys|
  assert_equal(context, choose_on_create(app, game, configuration, keys), 'Default Cancel or Escape changed the choices')
  assert_equal([], app.shown, 'Cancelling opened a table')
end
assert_equal(context, choose_on_create(app, game, configuration, [[38], [], [13]]), 'No native return option')
assert_equal([original['__live_session_id']], app.shown, 'Returning did not reopen the private visit')
assert_equal(1, broker.cores.size, 'The return opened a new native room')
assert(app.transport.membership_token(original).equal?(token), 'Returning joined the room again')
assert_equal(1, SpeechOutput.calls.count { |call| call.first.include?(context.first) }, 'The return prompt was announced twice')

choose_on_create(app, game, configuration, [[38], [], [13]], -> { Session.token = 'new-test-visit' })
assert_equal(1, app.shown.size, 'A sign-in under the same name reused a previous visit')
Session.token = 'original-test-visit'
choose_on_create(app, game, configuration, [[38], [], [13]], -> { app.lobby.close_table(original) })
assert_equal(['This table is no longer available.'], app.notices, 'A closed visit did not get a useful refusal')
assert_equal(1, app.shown.size, 'Closing a visit during the question reopened it')
assert_equal(1, broker.cores.size, 'A stale return created a new room')

app.send(:create_configured_table, game, configuration)
assert_equal(2, broker.cores.size, 'A fresh action after leaving did not create a room')
assert(app.shown.last != original['__live_session_id'], 'Explicit new creation returned an old visit')

translations = {'en' => 'Return to the table', 'pl' => 'Wróć do stołu', 'cs' => 'Vrátit se ke stolu',
  'es' => 'Volver a la mesa', 'ru' => 'Вернуться за стол'}
translations.each do |language, label|
  GameRoomLocalization.boot(host_language: language, settings: {'interface_language' => language, 'known_languages' => []})
  visible = choose_on_create(app, game, configuration, [[27]])
  assert_equal(label, visible[1][0], "Return action in the #{language} compiled catalog")
end
puts 'PASS native table-return form: safe default, cancellation, private re-open, login/closure race, fresh creation and five languages'
