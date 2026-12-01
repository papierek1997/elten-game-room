require_relative '../support/native_room_harness'
require_relative '../support/ui'
class Program
  def self.server_app(**); end
end
require_relative '../../__app'

# Both repository backends return ordered IDs, including gaps. A previously
# delivered, shorter worker snapshot must not rewind the announcement cursor.
row = Struct.new(:value, :counter) { def id; counter[0] += 1; value; end }
app = EltenGameRoom.allocate
app.define_singleton_method(:game_room_settings) { {} }
presenter = GameRoomEventPresenter.allocate
results = [32, TableActivityRepository::TABLE_LIMIT].map do |size|
  counter = [0]
  rows = (1..size).map { |i| row.new(i * 3, counter) }
  cursor = rows.last.value
  presenter.last_seen_activity_id = cursor
  app.instance_variable_set(:@last_seen_lobby_activity_id, cursor)
  actions = [
    -> { raise 'Waiting cursor rewound' unless app.send(:announce_new_table_activity, rows, after_id: cursor) == cursor },
    -> { raise 'Unchanged game activity' if presenter.process_table_activity(rows, viewer: 'Alice', text: ->(*) { raise 'Old activity repeated' }) },
    -> { app.send(:capture_lobby_activity, rows) }
  ]
  actions.map { |call| counter[0] = 0; call.call; counter[0] }
end
raise "Unchanged waiting/game/lobby activity was rescanned: #{results.inspect}" unless results.first == results.last && results.last.all? { |n| n <= 2 }
raise 'Late waiting-room snapshot rewound the cursor' unless app.send(:announce_new_table_activity, [], after_id: 15) == 15
puts "PASS unchanged waiting/game/lobby activity: #{results.inspect} ID reads for 32/2000 rows"
