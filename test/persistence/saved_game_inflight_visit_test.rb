require_relative '../support/saved_games_ui'

# Real archive/transport/use case with the in-process SDK. Inject only the
# interruption, after a known receipt. Observations come from the broker and
# the private resource store, not from a "success" return or a mock alert.
%i[member_in_dialog relogin_in_dialog archive relogin_after_freeze member_after_archive owner_after_archive
   endpoint_after_archive later_freeze before_close refused_close stable].each do |edge|
  $game_room_test_user, Session.token = 'Alice', 'first'
  broker = NativeLiveSessionsBroker.new
  app = SaveAppDriver.new(broker)
  game = GameRoomGames::FourInARow.new
  table = app.lobby.create_table(name: 'A save', owner: 'Alice', game: game.id, game_options: '{}',
    bot_count: 1, bot_names: ['pl20']).table
  players = ['Alice'] + GameRoomParticipants.bots_for(table['__id'], 1, names: ['pl20'])
  session = app.games.start_session(table: table, game: game.id, players: players, options: JSON.generate(game.default_options))
  store = app.send(:saved_games)
  transport = app.transport
  jobs = []
  network_task = app.method(:run_network_task)
  app.define_singleton_method(:run_network_task) do |title, **options, &work|
    jobs << title
    network_task.call(title, **options, &work)
  end
  hit = false
  change = -> do
    raise 'Repeated injected interruption' if hit
    hit = true
    case edge
    when :endpoint_after_archive
      new_connection = Object.new
      transport.define_singleton_method(:invitation_account_identity) { [new_connection, 'Alice'] }
    when :member_after_archive, :owner_after_archive, :member_in_dialog
      token = Object.new
      method = edge == :owner_after_archive ? :ownership_token : :membership_token
      transport.define_singleton_method(method) { |_| token }
    when :later_freeze
      transport.freeze_game(session)
      Session.token = 'again'
    else
      Session.token = 'again'
    end
  end
  app.define_singleton_method(:confirm) do |_|
    change.call if %i[member_in_dialog relogin_in_dialog].include?(edge)
    true
  end
  put = store.method(:put)
  store.define_singleton_method(:put) do |**options|
    put.call(**options).tap do
      change.call if %i[archive member_after_archive owner_after_archive endpoint_after_archive later_freeze].include?(edge)
    end
  end
  freeze_game = transport.method(:freeze_game)
  transport.define_singleton_method(:freeze_game) do |*args, **options|
    freeze_game.call(*args, **options).tap { change.call if edge == :relogin_after_freeze && !hit }
  end
  close = transport.method(:deactivate_table)
  transport.define_singleton_method(:deactivate_table) do |**options|
    next false if edge == :refused_close
    change.call if edge == :before_close
    close.call(**options)
  end
  result = app.send(:save_current_game, table, session, game)
  core = broker.cores.values.fetch(0)
  files = app.instance_variable_get(:@save_resources).list(timeout: 0)
  freezes = core.entries.filter_map { |e| p=e['packet']; [p.dig('data','frozen')] if p['kind']=='game_boundary' }.flatten
  raise "#{edge}: missed fixture boundary" unless hit || %i[stable refused_close].include?(edge)
  if %i[member_in_dialog relogin_in_dialog].include?(edge)
    raise "#{edge}: a second task was scheduled after obsolete consent" unless jobs == ['Checking game before saving']
  end
  before_upload = %i[member_in_dialog relogin_in_dialog relogin_after_freeze].include?(edge)
  raise "#{edge}: wrong number of private archives: #{files.size}" unless files.size == (before_upload ? 0 : 1)
  raise "#{edge}: an unconfirmed or obsolete operation closed the table" unless core.closed == (edge == :stable)
  raise "#{edge}: success did not match the confirmed close" unless !!result == (edge == :stable)
  expected = case edge
             when :member_in_dialog, :relogin_in_dialog then []
             when :stable, :member_after_archive, :owner_after_archive, :endpoint_after_archive then [true]
             when :later_freeze then [true, true]
             else [true, false]
             end
  raise "#{edge}: changed a foreign freeze or stranded our own: #{freezes.inspect}" unless freezes == expected
end
puts 'PASS ordinary save binds private upload and confirmed close to the same table visit'
