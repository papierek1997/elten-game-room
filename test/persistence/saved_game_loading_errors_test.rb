require_relative '../support/saved_games_ui'

$game_room_test_user = 'Alice'
missing = "The saved game is no longer available."
errors = []
[:absent, :timeout].each do |result|
  [:room, :resume, :info].each do |screen|
    app = SaveAppDriver.new(NativeLiveSessionsBroker.new)
    store = app.send(:saved_games)
    store.define_singleton_method(:list) { [{'game'=>'uno', 'id'=>'saved', 'saved_at'=>1,'players'=>['Alice']}] }
    store.define_singleton_method(:fetch) do |_|
      raise EltenAPI::LiveSessions::TimeoutError, 'unreachable' if result == :timeout
      nil
    end
    if screen == :room
      app.send(:resume_saved_game_at_table, {'resume_save_id'=>'saved'}, nil)
    else
      choices = [0, screen == :resume ? 0 : 1]
      app.define_singleton_method(:select_saved_game_item) { |*, **| choices.shift }
      app.send(:show_resumable_games)
    end
    errors << [screen,result] unless app.notices.count(missing) == (result == :absent ? 1 : 0) &&
      app.errors.size == (result == :timeout ? 1 : 0)
  end
end
assert(errors.empty?, "Storage errors confused with deleted games: #{errors.inspect}")
puts 'PASS Saved games: unavailable listing vs failed network fetch on resume, waiting room and details'
