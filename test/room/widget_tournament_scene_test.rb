require_relative '../support/widget_presets'
require_relative '../support/assertions'
require_relative '../support/server_table_access'
include GameRoomTest::Assertions

module EltenLink::Notifications; end  # Construction only; no notification I/O.

# A widget click schedules a fresh scene. Do not initialize the scene on
# behalf of the production entry, even when access was already confirmed.
probes = []
alerts = []
opened = []
provider = GameRoomTest::ServerTableAccess
host = Class.new(EltenGameRoom) do
  def prepare_game_room_update(*); false; end
  def prepare_local_directories; end
  def server_app_uuid; EltenGameRoom.server_app_uuid; end
  def self.refresh_tournament_deadlines; end
  def insert_scene(scene, _parallel); scene.program_main; end
end
GameRoomTournaments::Hub.define_singleton_method(:new) do |program:, mine:, **|
  Object.new.tap do |hub|
    hub.define_singleton_method(:run) do
      opened << [program, mine, *%i[@lobby @games @transport].map { |key| program.instance_variable_get(key) }]
    end
  end
end
host.define_method(:alert) { |message| alerts << message }
previous = nil
host.define_singleton_method(:server_table_access) { previous }
host.define_method(:check_server_table_access) do |announce:|
  probes << announce
  previous = provider.new(:available)
end
widget = host.new
widget.send(:launch_game_room_entry, :open_tournament_browser_from_widget)
widget.send(:launch_game_room_entry, :open_tournament_browser_from_widget)
assert_equal([false], probes)
assert_equal([], alerts)
assert_equal(2, opened.length)
assert_equal(3, [widget, *opened.map(&:first)].uniq.size)
opened.each do |_, mine, lobby, games, transport|
  assert(!mine && lobby && games && transport, 'Tournament entry is missing scene services')
end
previous = provider.new(:stamp_required)
widget.send(:launch_game_room_entry, :open_tournament_browser_from_widget)
assert_equal(2, opened.length)
assert_equal(1, alerts.size)
assert_equal([false], probes)
puts 'PASS first and repeat tournament browser launches initialize per-scene services and respect denied access'
