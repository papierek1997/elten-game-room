require_relative '../support/settings_widget'

now = 1.0
app = EltenGameRoom.allocate
app.instance_variable_set(:@server_tables, Struct.new(:available?).new(true))
app.define_singleton_method(:monotonic_time) { now }
app.define_singleton_method(:game_room_settings) { {} }
app.define_singleton_method(:lobby_announcement_enabled?) { |*| true }
app.define_singleton_method(:game_name) { |id| id }

activity = Object.new
calls, rows, displayed = [], [], []
activity.define_singleton_method(:select) do |order:, limit:|
  calls << limit
  raise EltenLink::Error, 'Unavailable' if calls.one?
  rows.reverse.take(limit)
end
entry = ->(id, user) { {'__id'=>id, 'table_id'=>12, 'game'=>'uno', 'kind'=>'joined',
  'actor'=>user, '__insertion_user'=>user, 'table_owner'=>'A'} }
rows << entry.call(1, 'Old')
work = GameRoomBackground::Work.new
app.instance_variable_set(:@lobby_activity_work, work)
app.instance_variable_set(:@table_activity, TableActivityRepository.new(server_tables: {'table_activity'=>activity}))
history = Object.new
history.define_singleton_method(:replace_entries) { |items| displayed.replace(items) }
poll = lambda do
  now += EltenGameRoom::LOBBY_ACTIVITY_POLL_INTERVAL + 1
  app.send(:poll_lobby_activity, nil, history)
  assert(wait_background_work(work), 'Read did not finish')
  app.send(:poll_lobby_activity, nil, history)
end
begin
  2.times { poll.call }
  rows << entry.call(2, 'Bob')
  rows << entry.call(3, 'Wrong').merge('__insertion_user'=>'Other')
  3.times { poll.call }
  assert(displayed.one? && displayed.first.include?('Bob') && displayed == $spoken_messages &&
    calls == [200,200,20,200,20,20], "Lobby replayed old or repeatedly fetched rejected rows: #{[$spoken_messages,calls].inspect}")
  rows << entry.call(4, 'Carol')
  20.times { |index| rows << entry.call(5 + index, 'Chat').merge('kind'=>'chat') }
  2.times { poll.call }
  assert(displayed.size == 2 && displayed.last.include?('Carol') && calls.last(3) == [20,200,20],
    'A page of chat hid a new arrival or forced full reloads')
  app.send(:reset_lobby_activity_cursor)
  rows.clear
  poll.call
  rows << entry.call(30, 'David')
  poll.call
  assert($spoken_messages.last.include?('David'), 'A successful empty baseline was ignored')
ensure
  work.close
end
puts 'PASS unavailable lobby history is not an empty baseline'
