require_relative '../support/background_help_game_screen'

# The game decision is a real board state. Vary only the already-presented
# ordered log; this measures presentation work, not the length of a real match.
counts = [32, 4096].map do |size|
  harness, screen = screen_fixture(GameRoomGames::FourInARow.new)
  repo = harness.repositories.fetch('Alice')
  replay = harness.replay('Alice')
  replay.accepted_events = (1..size).map { |i| {'__id' => i * 2} }
  read_id, reads = repo.method(:event_id), 0
  repo.define_singleton_method(:event_id) { |row| reads += 1; read_id.call(row) }
  screen.send(:process_new_events, replay)
  reads = 0
  screen.send(:process_new_events, replay)
  reads
end
raise "Unchanged replay rescanned event IDs: #{counts.inspect}" unless counts.last <= 8 && counts.first == counts.last
puts "PASS unchanged event cursor: #{counts.inspect} ID reads for 32/4096 already-presented rows"

# A stored packet is not necessarily a game-accepted move. Check exactly the
# recovered IDs in the accepted projection; don't enumerate earlier turns.
harness, screen = screen_fixture(GameRoomGames::FourInARow.new)
repo = harness.repositories.fetch('Alice')
view = harness.replay('Alice')
view.accepted_events = GameRoomSnapshot::EventLog.from_owned((1..512).map { |i| {'__id' => i * 2} })
alerts = []
screen.define_singleton_method(:alert) { |message| alerts << message }
reads = 0
meter = TracePoint.new(:call) { |t| reads += 1 if t.self.equal?(repo) && t.method_id == :event_id }
screen.instance_variable_set(:@pending_event_ids, [4, 1024])
meter.enable { screen.send(:verify_pending_move, view) }
raise "Confirmed native moves scanned #{reads} older event IDs" unless reads < 8 && alerts.empty?
screen.instance_variable_set(:@pending_event_ids, [4, 1023])
screen.send(:verify_pending_move, view)
screen.send(:verify_pending_move, view)
raise 'Missing accepted move was not reported exactly once' unless alerts.size == 1
puts 'PASS native move confirmation checks only pending identifiers, including a rejected one'
