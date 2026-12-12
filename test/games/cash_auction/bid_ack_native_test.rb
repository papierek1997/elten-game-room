require_relative '../../support/cash_auction_native'
require_relative '../../support/session_runner'
require_relative '../../../lib/game_screen'

module EltenAPI::Tasks
  class << self
    attr_accessor :bid_ack_probe, :bid_ack_after_probe
    alias run_without_bid_ack_probe run
    def run(**options, &block)
      bid_ack_probe&.call(options)
      result = run_without_bid_ack_probe(**options, &block)
      bid_ack_after_probe&.call(options)
      result
    end
  end
end

class CashBidAcknowledgementFixture
  Clock = Struct.new(:value) do
    def now(_session); value; end
    def server_now; value; end
  end
  attr_reader :h, :runner, :layout, :screen, :wait, :driver, :alerts

  def initialize(clock)
    $game_room_test_user = 'Alice'
    $currentthread = Thread.current
    @driver = CashAuctionNative::Driver.new
    game = GameRoomGames::CashAuction.new
    @h = NativeRoomHarness.new(game: game, users: %w[Alice Bob], options: game.table_creation_options)
    h.start
    @runner = runner_for(h)
    runner.instance_variable_set(:@clock, clock)
    h.view('Alice').next_random_values = Array.new(16, 1)
    step(h, runner)
    clock.value += 3
    step(h, runner)
    replay = h.replay('Alice')
    raise 'Bid ACK fixture did not enter auction' unless replay.state[:phase] == :auction && !replay.state[:chest]
    @layout = GameRoomLayout::Screen.new(view_spec: game.game_view_spec(replay, 'Alice'),
      user_items: replay.players, users_header: 'Players', phase: :active)
    layout.session_id = h.repositories['Alice'].session_id(h.session)
    layout.begin_bindings
    layout.focus_game(silent: true)
    layout.form.focus
    @screen = GameScreen.allocate
    {game: game, table: h.table, session: h.session, table_owner: 'Alice',
      repository: h.repositories['Alice'], session_runner: runner, layout: layout,
      pending_event_ids: [], game_services: {transport: h.transports['Alice']}}.each do |name, value|
      screen.instance_variable_set("@#{name}", value)
    end
    @alerts = []
    alerts = @alerts
    screen.define_singleton_method(:event_presentation_busy?) { false }
    screen.define_singleton_method(:alert) { |message| alerts << message }
    # Speech/history are separate from acknowledgement and draft ownership.
    screen.define_singleton_method(:process_new_events) { |_replay| }
    screen.define_singleton_method(:refresh_history_control) { |_replay| }
    @wait = GameScreen::WaitState.new(replay: replay,
      revision: h.repositories['Alice'].events_revision(replay.accepted_events),
      session: h.session, actor: 'Alice', membership: h.transports['Alice'].membership_token(h.table['__id']))
    screen.send(:bind_wait_surface, wait, layout, -> { screen.send(:remember_layout_position, layout) })
  end

  def field; layout.surface.fields.first; end

  def type(text)
    field.set_text('')
    field.restore_selection(index: 0, check: 0)
    type_digits(text)
    raise 'Native bid did not receive the typed text' unless field.text == text
  end

  def type_digits(text)
    driver.frame(layout.form, text.chars.flat_map { |character| driver.tap(character.ord) }, characters: text)
  end

  def enter
    driver.frame(layout.form, driver.tap(13))
    raise 'Native Enter bypassed GameScreen binding' unless wait.action == :game_action
  end

  def submit(inline: false)
    h.as('Alice') do
      inline ? screen.send(:handle_inline_wait, wait, layout) : screen.send(:submit_action, wait.replay)
    end
  end

  def refresh
    # This is the same saved surface state consumed by prepare_action_view.
    layout.update(view_spec: h.game.game_view_spec(h.replay('Alice'), 'Alice'),
      surface_state: screen.instance_variable_get(:@surface_state),
      user_items: %w[Alice Bob], users_header: 'Players', history_items: [], phase: :active)
  end

  def close
    layout&.form&.game_room_pending_operation&.close
    runner&.close
    h&.users&.each { |user| h.as(user) { h.view(user)&.close } }
    $activecontrols = $lastactivecontrols = []
  end
end

original_now = Time.method(:now)
clock = CashBidAcknowledgementFixture::Clock.new(original_now.call.to_i)
Time.define_singleton_method(:now) { Time.at(clock.value) }
begin
  [false, true].each do |inline|
    [
      [:unchanged, '125', nil, '150'], [:new_draft, '125', '500', '500'],
      [:retyped_same, '125', '125', '125'], [:different_session, '125', nil, '125'],
      [:invalid, '99999999', nil, '100'], [:invalid, '1', nil, '100'],
      [:invalid, '99999999', '500', '500'], [:invalid, '1', '1', '1'],
      [:deadline, '125', nil, '125']
    ].each do |boundary, initial, edit_while_pending, expected|
      f = CashBidAcknowledgementFixture.new(clock)
      begin
        f.type(initial)
        f.enter
        original_replay = f.wait.replay
        presented = []
        f.screen.define_singleton_method(:process_new_events) { |view| presented << [:events, view] }
        f.screen.define_singleton_method(:refresh_history_control) { |view| presented << [:history, view] }
        submitted = f.screen.instance_variable_get(:@selected_surface_action)
        raise 'Native bid lacked its immutable edit receipt' unless submitted['_text_input'].length == 2
        before = f.h.events('Alice').length
        if boundary == :deadline
          # Planning sees an open auction; the confirmed server timestamp is
          # at its deadline. A native append ACK must not masquerade as a bid.
          native = f.h.view('Alice')
          original_push = native.method(:stack_push)
          deadline = f.h.replay('Alice').state[:auction_deadline]
          native.define_singleton_method(:stack_push) do |packet, message_id:|
            clock.value = deadline
            original_push.call(packet, message_id: message_id)
          end
        end
        captured = false
        EltenAPI::Tasks.bid_ack_probe = lambda do |options|
          next unless !captured && options[:ui].is_a?(GameRoomUI::PendingOperation)
          captured = true
          f.type(edit_while_pending) if edit_while_pending
        end
        EltenAPI::Tasks.bid_ack_after_probe = lambda do |options|
          # The native write succeeded for the old session, but the currently
          # displayed session changed before its acknowledgement reached UI.
          f.layout.session_id += 1 if boundary == :different_session && options[:ui].is_a?(GameRoomUI::PendingOperation)
        end
        f.submit(inline: inline)
        raise 'Bid did not use the actual network-task UI boundary' unless captured
        if boundary == :different_session
          raise 'An old receipt updated the new game or its history' unless presented.empty? &&
            f.wait.replay.equal?(original_replay) && f.screen.instance_variable_get(:@pending_event_ids).empty?
        elsif boundary == :unchanged && inline
          raise 'Current inline receipt did not present its own events and history once' unless
            presented == [[:events, f.wait.replay], [:history, f.wait.replay]] && !f.wait.replay.equal?(original_replay)
        end
        if edit_while_pending
          raise 'ACK overwrote newer input' unless f.field.text == edit_while_pending
        end
        f.refresh
        raise "#{inline ? 'inline' : 'ordinary'} #{boundary}: refresh restored the submitted bid from stale saved state" unless f.field.text == expected
        inserted = f.h.events('Alice').drop(before)
        if boundary == :invalid
          error = f.h.game.move_error_for(:invalid_bet, selection: submitted, replay: f.wait.replay, actor: 'Alice')
          raise 'Invalid amount should report the limit once without placing a bid' unless inserted.empty? && f.alerts == [error]
          unless edit_while_pending
            raise 'Refusal lost the selected minimum or focus' unless [f.field.index, f.field.check] == [0, 3] && f.layout.focus_location == [:game, 0]
            f.wait.action = nil
            f.type_digits('150') # no selection, deletion or replacement before retry
            f.enter
            f.submit(inline: inline)
            f.refresh
            retry_bids = f.h.events('Alice').drop(before)
            raise 'Retry did not place exactly the corrected bid' unless retry_bids.length == 1 && retry_bids.first['action'] == 'bid' &&
              f.h.replay('Alice').state[:highest] == 150 && f.field.text == '175' && f.alerts == [error]
          end
        else
          raise 'ACK test did not append exactly the original bid' unless inserted.length == 1 && inserted.first['action'] == 'bid' && inserted.first['value'].split('|').last == initial
          raise 'Local edit receipt leaked into a native packet' if JSON.generate(f.h.core.entries).include?('_text_input')
          if boundary == :deadline
            raise "A stored but late bid did not explain the deadline: #{f.alerts.inspect}" unless
              f.alerts == ['Bidding has ended. Your bid was not accepted.']
            raise 'A late bid changed the actual auction' unless f.h.replay('Alice').state[:highest].zero?
            raise 'A late native bid appeared in accepted history' if f.h.replay('Alice').accepted_events.include?(inserted.first)
          end
        end
      ensure
        EltenAPI::Tasks.bid_ack_probe = nil
        EltenAPI::Tasks.bid_ack_after_probe = nil
        f&.close
      end
    end
  end
  [false, true].each do |inline|
    [false, true].each do |rematch|
      f = CashBidAcknowledgementFixture.new(clock)
      guest = nil
      begin
        f.type('301') # Beats 300 but not the new 330 minimum.
        f.enter
        raise 'Fixture did not capture the opening bid' unless f.wait.replay.state[:highest].zero?
        guest = runner_for(f.h, 'Bob')
        guest.instance_variable_set(:@clock, clock)
        step(f.h, guest, 'Bob')
        other = f.h.replay('Bob')
        offer = {'kind'=>'question', 'action'=>'submit', 'question_id'=>f.h.game.surface_spec(other, 'Bob').id, 'answer'=>'300'}
        status, = f.h.as('Bob') { guest.submit(session: f.h.session, replay: other, selection: offer, actor: 'Bob') }
        raise 'Concurrent bid was not accepted' unless status == :ok && f.h.replay('Alice').state[:highest] == 300
        before = f.h.events('Alice').length
        if rematch
          EltenAPI::Tasks.bid_ack_after_probe = lambda do |opts|
            f.layout.session_id += 1 if opts[:ui].is_a?(GameRoomUI::PendingOperation)
          end
        end
        f.submit(inline: inline)
        expected = rematch ? [] : ['Minimum bid: 330.']
        raise "A rejected bid must explain the latest offer exactly once: #{f.alerts.inspect}" unless f.alerts == expected
        f.refresh unless rematch
        raise 'Late refusal edited a different game or retained the invalid bid' unless f.field.text == (rematch ? '301' : '330')
        raise 'Refusal should not post a second bid' unless before == f.h.events('Alice').length && f.h.replay('Alice').state[:highest] == 300
      ensure
        EltenAPI::Tasks.bid_ack_after_probe = nil
        guest&.close
        f.close
      end
    end
  end
  [false, true].each do |inline|
    f = CashBidAcknowledgementFixture.new(clock)
    begin
      f.type('125')
      f.enter
      seen = false
      EltenAPI::Tasks.bid_ack_probe = lambda do |opts|
        next unless !seen && opts[:ui].is_a?(GameRoomUI::PendingOperation)
        seen = true
        # A held Enter must not resubmit the same offer. An explicitly
        # entered higher offer must survive the preceding acknowledgement.
        f.driver.frame(f.layout.form, f.driver.tap(13))
        f.type('400')
        f.driver.frame(f.layout.form, f.driver.tap(13))
        f.driver.frame(f.layout.form, f.driver.tap(13))
      end
      f.submit(inline: inline)
      raise 'A valid second bid required another Enter after the previous write' unless
        seen && f.screen.send(:pending_move_ready?)
      f.h.as('Alice') { f.screen.send(:submit_pending_move) }
      f.refresh
      bids = f.h.replay('Bob').accepted_events.select { |row| row['action'] == 'bid' }
      raise 'Lost or duplicated a bid, or cleared the wrong draft' unless
        bids.map { |row| row['value'].split('|').last } == %w[125 400] &&
        f.field.text == '440' && f.alerts.empty? && !f.screen.send(:pending_move_ready?)
    ensure
      EltenAPI::Tasks.bid_ack_probe = nil
      f.close
    end
  end
  [:screen_backoff, :runner_backoff, :refresh_frame].each do |boundary|
    f = CashBidAcknowledgementFixture.new(clock)
    begin
      said = []
      f.screen.define_singleton_method(:speak) { |message| said << message }
      sync = f.runner.instance_variable_get(:@sync)
      f.type('225')
      if boundary == :runner_backoff
        f.enter
        sync.request_recovery!(delay: 5)
        f.submit
      else
        f.screen.instance_variable_set(:@automatic_recovery_pending, true) if boundary == :screen_backoff
        f.wait.action = :room_refresh if boundary == :refresh_frame
        2.times { f.driver.frame(f.layout.form, f.driver.tap(13)) }
      end
      raise "#{boundary}: wrote before synchronization" unless f.h.replay('Bob').state[:highest].zero?
      raise "#{boundary}: reused a generic wait or repeated the notice: #{said.inspect}" unless
        said == (boundary == :refresh_frame ? [] : ['Move queued until the connection is restored.'])
      raise "#{boundary}: gesture was lost" unless f.screen.instance_variable_get(:@pending_move_intent)
      sync.synchronized!
      f.screen.instance_variable_set(:@automatic_recovery_pending, false)
      f.type('450') # not submitted; do not reread or erase it when 225 arrives
      raise "#{boundary}: no automatic drain" unless f.screen.send(:pending_move_ready?) &&
        f.h.as('Alice') { f.screen.send(:submit_pending_move) }
      bids = f.h.replay('Bob').accepted_events.select { |row| row['action'] == 'bid' }
      raise "#{boundary}: wrong number, duplicate, or lost a newer draft" unless
        bids.map { |row| row['value'].split('|').last } == ['225'] && f.field.text == '450' && f.alerts.empty?
    ensure
      f.close
    end
  end
  [:before, :after].each do |fault|
    f = CashBidAcknowledgementFixture.new(clock)
    begin
      # Keep the HTTP timeout separate from the push notification in this test.
      f.h.broker.automatic_delivery = false
      f.type('225')
      f.enter
      f.h.view('Alice').fail_next_push = fault
      f.submit
      notice = 'No confirmation for this move yet. The game is checking the table; do not send it again.'
      raise "#{fault}: a lost reply asked for a fresh bid: #{f.alerts.inspect}" unless f.alerts == [notice]
      2.times { f.driver.frame(f.layout.form, f.driver.tap(13)) }
      raise "#{fault}: a held Enter queued a second copy of the unresolved bid" if f.screen.instance_variable_get(:@pending_move_intent)
      f.h.as('Alice') { f.h.transports['Alice'].reconcile(f.h.table['__id']) }
      f.h.broker.deliver(duplicate: true)
      f.screen.instance_variable_set(:@automatic_recovery_pending, false)
      f.h.users.each do |user|
        bids = f.h.replay(user).accepted_events.select { |row| row['action'] == 'bid' }
        raise "#{fault}: #{user} saw a lost or repeated bid" unless bids.map { |row| row['value'].split('|').last } == ['225']
      end
      raise "#{fault}: an ambiguous write was submitted again by the screen" if f.screen.send(:pending_move_ready?)
    ensure
      f.close
    end
  end
  puts 'PASS native Cash bids: latest limits and deadline, one Enter during writes/reads/recovery, lost replies without duplicate bids'
ensure
  EltenAPI::Tasks.bid_ack_probe = nil
  EltenAPI::Tasks.bid_ack_after_probe = nil
  Time.define_singleton_method(:now, original_now)
end
