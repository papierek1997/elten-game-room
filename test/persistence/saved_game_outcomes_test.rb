require_relative '../support/saved_games_ui'

$game_room_test_user = 'Alice'
game = GameRoomGames::FourInARow.new
errors = []
%i[verify lost_ack close quota verify_release close_release].each do |fault|
  broker = NativeLiveSessionsBroker.new
  app = SaveAppDriver.new(broker)
  files = app.instance_variable_get(:@save_resources)
  table = app.lobby.create_table(name:'Saving',game:game.id,owner:'Alice',
    game_options:JSON.generate(game.default_options),bot_count:1,bot_names:['pl20']).table
  players = ['Alice'] + GameRoomParticipants.bots_for(table['__id'],1,names:['pl20'])
  session = app.games.start_session(table:table,game:game.id,players:players,options:table['game_options'])
  release_failure = [:verify_release, :close_release].include?(fault)
  if release_failure
    freeze_game = app.transport.method(:freeze_game)
    app.transport.define_singleton_method(:freeze_game) do |current, **options|
      raise EltenAPI::LiveSessions::TimeoutError, 'unlock failed' if options[:frozen] == false
      freeze_game.call(current, **options)
    end
  end
  case fault
  when :verify, :verify_release
    files.corrupt = true
  when :lost_ack
    files.lost_reply = true
    read = files.method(:list)
    files.define_singleton_method(:list) do |**opts|
      rows = read.call(**opts)
      raise EltenAPI::LiveSessions::TimeoutError, 'lost verification' unless rows.empty?
      rows
    end
  when :close, :close_release
    broker.endpoint('Alice').define_singleton_method(:close_session) { |_| raise EltenAPI::LiveSessions::TimeoutError, 'close' }
  when :quota
    files.quota = 0
  end
  assert(!app.send(:save_current_game,table,session,game), 'An unconfirmed operation closed the table')
  files.corrupt = false
  files.singleton_class.remove_method(:list) if fault == :lost_ack
  rows = app.send(:saved_games).list
  assert(rows.size == (fault == :quota ? 0 : 1), 'Unexpected archive count')
  assert(!!app.games.snapshot_for(session).session['__frozen'] == release_failure, 'Unexpected state of the save freeze')
  expected = case fault
  when :close, :close_release then 'The game was saved, but'
  when :quota then 'not enough space'
  else 'Check Saved games'
  end
  errors << [fault, app.notices.last] unless app.notices.last.to_s.include?(expected)
end
assert(errors.empty?, "Incorrect recovery advice: #{errors.inspect}")
puts 'PASS Account saves: quota, accepted upload with uncertain verification, confirmed save with failed close'
