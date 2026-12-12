require_relative "../support/settings_widget"
require_relative "../support/statistics_screen"
require_relative "../../lib/game_room_presence_collector"

Session.define_singleton_method(:token) { "activity-test-login" }

assert(EltenGameRoom.room_presence_collector.nil?, "An inactive application runtime created a presence collector")

class AppPresenceStore
  attr_reader :writes
  def initialize; @writes = []; end
  def publish(rooms, cancellation_token: nil); @writes << rooms; true; end
end

store = AppPresenceStore.new
collector = GameRoomPresence::Collector.new(user: "Alice", store: store,
  current_user: -> { "Alice" }, synchronize_clock: -> {})
klass = Class.new(EltenGameRoom)
klass.define_method(:prepare_local_directories) {} # No installed storage in this collector fixture.
klass.define_singleton_method(:room_presence_collector) { collector }
app = klass.new
endpoint = Object.new
endpoint.define_singleton_method(:closed?) { false }
endpoint.define_singleton_method(:user) { "Alice" }
metadata = {"kind" => "elten_game_room_table", "table_id" => 22,
  "statistics_room_id" => "22222222-2222-4222-8222-222222222222"}
session = Struct.new(:metadata).new(metadata)
session.define_singleton_method(:closed?) { false }
endpoint.define_singleton_method(:sessions) { [session] }
transport = Object.new
transport.singleton_class.attr_accessor :presence_listener
transport.define_singleton_method(:start) { true }
transport.define_singleton_method(:active_membership?) { |_id| true }
reads = []
transport.define_singleton_method(:room_snapshot) do |id, force:, read_only:, timeout:, cancellation_token:|
  assert(read_only && timeout == 5, "Presence did not request a bounded read-only native snapshot")
  reads << [id, force]
  {table: {"__statistics_room_id" => metadata["statistics_room_id"], "game" => "tic_tac_toe", "private" => true,
    "status" => "waiting"}, members: %w[Alice Bob], bots: [], observers: ["Bob"]}
end
app.instance_variable_set(:@transport, transport)
app.define_singleton_method(:live_sessions) { endpoint }
managed = []
app.define_singleton_method(:manage) { |resource| managed << resource; resource }
app.send(:register_room_presence)
app.send(:register_room_presence)
assert(managed.length == 1, "Repeated initialization registered multiple room presence sources")
assert(collector.heartbeat && reads == [[22, true]], "Presence did not use the existing transport's fresh authorized room snapshot")
assert(store.writes.last.first.values_at("private_room", "people") == [true, 2], "Private room members or observers were omitted")
managed.first.close
collector.heartbeat
assert(store.writes.last == [], "Disposing the program did not clear its registered room")
app2 = klass.new
%w[server_tables game_room_users table_activity lobby games invitations invitation_notifications].each do |field|
  app2.instance_variable_set("@#{field}", Object.new)
end
app2.instance_variable_set(:@transport, transport)
app2.define_singleton_method(:live_sessions) { endpoint }
managed2 = []
app2.define_singleton_method(:manage) { |resource| managed2 << resource; resource }
app2.send(:initialize_services)
assert(managed2.length == 1, "Normal service initialization omitted presence registration")
managed2.first.close
GameRoomPresence::Schema::TABLES.each do |name, schema|
  assert(EltenGameRoom::SERVER_TABLES[name] == schema, "Current-room schema is not declared by the application")
end
original_menu = GameRoomScreens::MainMenu.method(:new)
choices = [GameRoomScreens::MenuResult.new(action: :room_activity, index: 2), GameRoomScreens::MenuResult.new(action: :exit, index: 2)]
indexes = []
GameRoomScreens::MainMenu.define_singleton_method(:new) do |**options|
  indexes << options[:index]
  raise "Main menu did not exit" if choices.empty?
  choice = choices.shift
  Object.new.tap { |screen| screen.define_singleton_method(:wait) { choice } }
end
opened = []
app.define_singleton_method(:show_room_activity) { opened << :presence }
app.define_singleton_method(:load_lobby_history) { [] }
app.define_singleton_method(:confirm) { |_message| true }
app.instance_variable_set(:@server_tables, Object.new.tap { |tables| tables.define_singleton_method(:available?) { false } })
begin
  app.send(:show_main_menu)
  assert(opened == [:presence] && indexes == [0, 2], "Current-room context action lost its dispatch or selected item")
ensure
  GameRoomScreens::MainMenu.define_singleton_method(:new, original_menu)
end
require_relative "../../lib/game_room_presence_screen"
constructor = GameRoomPresenceScreen.method(:new)
viewed = []
token = EltenAPI::Tasks::CancellationToken.new
store.define_singleton_method(:report) do |cancellation_token:|
  assert(cancellation_token.equal?(token), "Current-room reader lost cancellation")
  {"public_rooms" => 0, "private_rooms" => 1, "people" => 2}
end
GameRoomPresenceScreen.define_singleton_method(:new) do |**options|
  Object.new.tap { |screen| screen.define_singleton_method(:run) { viewed << options[:reader].call(token) } }
end
app3 = klass.new
available_tables = Struct.new(:access_state) do
  def available?; true; end
end.new(:available)
app3.instance_variable_set(:@server_tables, available_tables)
begin
  app3.send(:show_room_activity)
  assert(viewed == [{"public_rooms" => 0, "private_rooms" => 1, "people" => 2}], "The current-room screen was not connected to the real reader contract")
ensure
  GameRoomPresenceScreen.define_singleton_method(:new, constructor)
end
factory = Class.new(EltenGameRoom)
factory.define_method(:prepare_local_directories) {}
factory.define_singleton_method(:app_runtime) { :runtime }
factory.define_singleton_method(:server_app_uuid) { "presence-app" }
factory.define_singleton_method(:analytics_storage) { factory }
storage_calls, constructor_calls = 0, 0
storage_available, backend_available = false, false
client_state = {"version" => 1, "accounts" => {}}
factory.define_singleton_method(:update_json) do |_path, default:, &operation|
  storage_calls += 1
  raise IOError, "presence storage unavailable" unless storage_available
  operation.call(client_state)
  client_state
end
original_store = GameRoomPresence::Store.method(:new)
recovered_store = AppPresenceStore.new
GameRoomPresence::Store.define_singleton_method(:new) do |**options|
  constructor_calls += 1
  raise IOError, "presence backend unavailable" unless backend_available
  identity = options.fetch(:reporter_key)
  assert(options[:user] == "alice" && identity.respond_to?(:call), "Missing account or lazy reporter identity")
  recovered_store.define_singleton_method(:publish) do |rows, cancellation_token: nil|
    @identity ||= identity.call
    assert(@identity == client_state["accounts"]["alice"], "Recovered identity was not persisted")
    super(rows, cancellation_token: cancellation_token)
  end
  recovered_store
end
begin
  recovering_app = factory.new
  %w[server_tables game_room_users table_activity lobby games invitations invitation_notifications].each do |field|
    recovering_app.instance_variable_set("@#{field}", Object.new)
  end
  recovering_app.instance_variable_set(:@transport, transport)
  recovering_app.define_singleton_method(:live_sessions) { endpoint }
  recovering_sources = []
  recovering_app.define_singleton_method(:manage) { |resource| recovering_sources << resource; resource }
  recovering_app.send(:initialize_services)
  assert(recovering_sources.length == 1, "Transient presence storage failure permanently lost the open program's source")
  assert(storage_calls == 0 && constructor_calls == 0, "Presence registration performed storage or backend I/O")
  recovering_collector = factory.room_presence_collector
  assert(!recovering_collector.heartbeat && recovering_collector.last_error.is_a?(IOError),
    "Unavailable backend was not isolated in the heartbeat")
  assert(constructor_calls == 1 && storage_calls.zero?, "Opening a store accessed the sender identity")
  backend_available = true
  assert(!recovering_collector.heartbeat && constructor_calls == 2 && storage_calls == 1,
    "Failure to persist the identity did not stop publication")
  storage_available = true
  assert(recovering_collector.heartbeat && recovered_store.writes.last.first["people"] == 2,
    "Presence did not recover its original source without reopening the program")
  calls = [storage_calls, constructor_calls]
  assert(recovering_collector.store.equal?(recovered_store) && factory.room_presence_collector.equal?(recovering_collector),
    "Recovered presence did not retain its collector and store")
  assert(recovering_collector.heartbeat && [storage_calls, constructor_calls] == calls,
    "A successful presence store was not cached")
  recovering_sources.first.close
  assert(recovering_collector.heartbeat && recovered_store.writes.last == [], "Recovered presence lost managed cleanup")
  # A previous invocation left a denied provider bound to this login. The new
  # invocation creates its transport before it probes the replacement provider.
  tables = Struct.new(:available) do
    def reset_access!; self.available = false; end
    def available?; available; end
    def check_access(username:); self.available = username == "Alice"; end
  end.new(false)
  factory.server_table_access = tables
  reopened = factory.new
  %w[game_room_users table_activity lobby games invitations invitation_notifications].each do |field|
    reopened.instance_variable_set("@#{field}", Object.new)
  end
  reopened.instance_variable_set(:@server_tables, tables)
  reopened.instance_variable_set(:@transport, transport)
  reopened.define_singleton_method(:live_sessions) { endpoint }
  reopened.define_singleton_method(:run_network_task) { |*, **, &operation| operation.call }
  registrations = []
  reopened.define_singleton_method(:manage) { |resource| registrations << resource; resource }
  reopened.send(:initialize_services)
  assert(registrations.empty?, "The blocked entry registered a presence source")
  2.times { assert(reopened.send(:check_server_table_access), "Reopened table access was not confirmed") }
  assert(registrations.size == 1 && transport.presence_listener.equal?(registrations.first),
    "A new invocation did not restore exactly one live presence listener after an earlier denial")
  assert(recovering_collector.heartbeat && recovered_store.writes.last.first["people"] == 2, "Restored source reported no rooms")
  registrations.first.close
  assert(recovering_collector.heartbeat && recovered_store.writes.last.empty?, "Reopening left a stale managed room")
  factory.server_table_access = nil
ensure
  GameRoomPresence::Store.define_singleton_method(:new, original_store)
end
runtime_available = false
factory.define_singleton_method(:app_runtime) { runtime_available ? :runtime : nil }
report_reads = 0
recovered_store.define_singleton_method(:report) do |cancellation_token:|
  report_reads += 1
  assert(cancellation_token.is_a?(EltenAPI::Tasks::CancellationToken) && !cancellation_token.cancelled?, "Recovered screen lost cancellation")
  {"public_rooms" => 0, "private_rooms" => 1, "people" => 2}
end
screen_app = factory.new
screen_app.instance_variable_set(:@server_tables, available_tables)
original_wait, original_name = Form.instance_method(:wait), Session.method(:name)
account = "Alice"
Session.define_singleton_method(:name) { account }
Form.define_method(:wait) do
  summary, refresh = fields
  settle_statistics(self)
  assert(summary.text.include?("Room activity could not be loaded."), "Unavailable factory was not shown as unavailable")
  runtime_available = true
  refresh.trigger(:press)
  settle_statistics(self)
  assert(summary.text.include?("People in rooms: 2") && report_reads == 1,
    "Refresh retained the failed factory result instead of recovering in the open screen")
  account = "ALICE"
  refresh.trigger(:press)
  settle_statistics(self)
  assert(summary.text.include?("People in rooms: 2") && report_reads == 2,
    "Original-account capitalization prevented screen recovery")
  account = "Bob"
  refresh.trigger(:press)
  settle_statistics(self)
  assert(instance_variable_get(:@statistics_update).nil? && report_reads == 2,
    "An old presence screen stayed active under a new account")
end
begin
  screen_app.send(:show_room_activity)
ensure
  Form.define_method(:wait, original_wait)
  Session.define_singleton_method(:name, original_name)
end
puts "PASS room presence initialization, managed sources, schema, menu, screen reader and lazy storage/backend recovery"
