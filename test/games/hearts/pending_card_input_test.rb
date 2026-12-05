require_relative '../../support/cash_auction_native'
require_relative '../../support/session_runner'
require_relative '../../../games/hearts_support/hearts_table'

# The native hand changes only on ACK. Select three different visible cards
# while the first write still owns the form, using the normal game runner.
module HeartsPendingCardProbe
  attr_accessor :during_card_write
  def run(**options, &block)
    during_card_write&.call(options)
    super
  end
end
EltenAPI::Tasks.singleton_class.prepend(HeartsPendingCardProbe)
$game_room_test_user = 'Alice'
$currentthread = Thread.current
game = GameRoomGames::HeartsTable.new
h = NativeRoomHarness.new(game: game)
begin
  h.start
  runner = runner_for(h)
  step(h, runner, count: 2)
  replay = h.replay('Alice')
  raise 'Hearts must open in the passing phase' unless replay.state[:phase] == :passing
  driver = CashAuctionNative::Driver.new
  layout = GameRoomLayout::Screen.new(view_spec: game.game_view_spec(replay, 'Alice'),
    user_items: replay.players, users_header: 'Players', phase: :active)
  layout.session_id = h.repositories['Alice'].session_id(h.session)
  layout.begin_bindings
  layout.focus_game(silent: true)
  layout.form.focus
  screen = GameScreen.allocate
  {game: game, table: h.table, session: h.session, table_owner: 'Alice', repository: h.repositories['Alice'],
    session_runner: runner, layout: layout, pending_event_ids: [], game_services: {transport: h.transports['Alice']}}.each do |k,v|
    screen.instance_variable_set("@#{k}", v)
  end
  screen.define_singleton_method(:alert) { |message| raise "Unexpected refusal: #{message}" }
  wait = GameScreen::WaitState.new(replay: replay, session: h.session, actor: 'Alice',
    membership: h.transports['Alice'].membership_token(h.table['__id']))
  screen.send(:bind_wait_surface, wait, layout, -> { screen.send(:remember_layout_position, layout) })
  cards = layout.surface.instance_variable_get(:@cards).fetch('hand').first(3).map(&:id)
  driver.frame(layout.form, driver.tap(13))
  raise 'First card not bound to Enter' unless wait.action == :game_action
  entered = false
  EltenAPI::Tasks.during_card_write = lambda do |opts|
    next if entered || !opts[:ui].is_a?(GameRoomUI::PendingOperation)
    entered = true
    driver.frame(layout.form, driver.tap(13))  # same card still under the cursor
    2.times do
      driver.frame(layout.form, driver.tap(0x28))
      driver.frame(layout.form, driver.tap(13))
    end
    driver.frame(layout.form, driver.tap(13))
  end
  h.as('Alice') do
    raise 'First card was not passed' unless screen.send(:submit_action, replay)
    2.times do
      raise 'A selected card was lost' unless screen.send(:pending_move_ready?) && screen.send(:submit_pending_move)
    end
    raise 'Repeated Enter queued a fourth card' if screen.send(:pending_move_ready?)
  end
  h.users.each do |actor|
    raise "Cards missing, duplicated or reordered for #{actor}" unless h.replay(actor).state[:passes]['Alice'] == cards
  end
  puts 'PASS three distinct native Hearts selections reach every seat once and in order during an outstanding card write'
ensure
  EltenAPI::Tasks.during_card_write = nil
  runner&.close
  h.users.each { |actor| h.as(actor) { h.view(actor)&.close } }
end
