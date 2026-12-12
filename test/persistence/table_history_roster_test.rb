require_relative '../support/saved_games_ui'
require_relative '../support/native_room_harness'

game = GameRoomGames::FourInARow.new
room = NativeRoomHarness.new(game:game, users:%w[Alice Bob])
room.start
room.as('Alice') do
  program = SaveAppDriver.new(room.broker)
  repository, transport = room.repositories.fetch('Alice'), room.transports.fetch('Alice')
  program.instance_variable_set(:@transport,transport)
  program.instance_variable_set(:@games,repository)
  program.define_singleton_method(:game_local_services) { {transport:transport} }
  exports = []
  program.define_singleton_method(:save_table_history) do |entries, game:, players:|
    exports << [players, entries.map(&:text), game.id]
  end
  screen = program.send(:build_game_screen, room.session, game, table:room.table, layout:nil)
  screen.send(:save_presented_history, room.replay('Alice'))
  assert(exports.last.first == %w[Alice Bob], 'The first roster is incorrect')
  transport.set_seat_controller(room.table, session_id:room.session['__id'], seat:'Bob', bot:true)
  snapshot = repository.snapshot_for(room.session,force_events:true)
  updated = game.replay(snapshot.session,snapshot.events,repository)
  assert(GameRoomParticipants.bot?(updated.players.last),'Test did not replace Bob')
  screen.send(:save_presented_history, updated)
  names, history, id = exports.last
  assert(names == updated.players.map { |name| GameRoomParticipants.display_name(name) }, 'Export retained the original seats')
  assert(id == game.id && history.first.include?('Bob'), 'Historical authors must not be rewritten')
end
puts 'PASS exported history uses the displayed game roster without rewriting its entries'
