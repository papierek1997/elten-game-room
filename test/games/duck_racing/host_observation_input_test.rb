require_relative '../../support/duck_challenge_native'
require_relative '../../support/duck_game_adapter'
require_relative 'client_helpers'
require_relative '../../../lib/game_screen'

class DuckHostObservationInput
  include DuckClientTest

  def run
    driver = DuckChallengeNativeDriver.new
    harness = DuckGameAdapterTest::Harness.new(count: 3)
    game = harness.game
    bots = GameRoomParticipants.bots_for(18, 2, names: %w[pl01 pl02])
    %w[dice_duel audio_ball axel_pong].each do |kind|
      replay = make_replay(kind, players: ['Alice', *bots], participants: [1, 2])
      keys = game.game_shortcuts(replay, 'Alice')
      %w[t s v].each { |key| assert(keys.any? { |shortcut| shortcut.key == key }, "#{kind}: missing spectator #{key}") }
      assert(keys.none? { |shortcut| shortcut.key == 'space' }, 'Spectating host received a play action')
      next unless kind == 'dice_duel'

      layout = GameRoomLayout::Screen.new(view_spec: game.game_view_spec(replay, 'Alice'),
        user_items: replay.players, users_header: 'Players', phase: :active)
      layout.session_id = harness.session.fetch('__id')
      layout.begin_bindings
      screen = GameScreen.allocate
      buffer = GameRoomUI::ChatSendBuffer.new
      {game: game, repository: harness.repository, session: harness.session, table: {'__id'=>18},
        session_runner: Object.new, layout: layout, table_owner: 'Alice', game_services: {},
        send_chat: true, chat_sends: buffer, chat_control: layout.chat}.each { |key, value| screen.instance_variable_set("@#{key}", value) }
      said = []
      screen.define_singleton_method(:speak) { |text, **_| said << text }
      screen.define_singleton_method(:event_presentation_busy?) { false }
      screen.define_singleton_method(:action_time) { 0 }
      remember = -> { screen.send(:remember_layout_position, layout) }
      wait = GameScreen::WaitState.new(replay: replay, session: harness.session, actor: 'Alice')
      screen.send(:bind_wait_shortcuts, wait, layout, remember)
      screen.send(:bind_wait_chat, wait, layout, remember)
      [:check_signal, :room_refresh, :presentation_refresh, :back].each do |reason|
        wait.action = reason
        said.clear
        layout.form.trigger(:key_t)
        layout.chat.set_text("hello #{reason}")
        2.times { layout.chat.trigger(:select) }
        item = buffer.take(**screen.send(:chat_context))
        if reason == :back
          assert(said.empty? && item.nil?, 'A leaving form must not read or send')
        else
          assert(!said.empty?, 'A scheduled view refresh swallowed the turn shortcut')
          assert_equal("hello #{reason}", item&.message, 'A scheduled refresh swallowed Enter')
          buffer.complete(item, success: true)
          assert_equal(nil, buffer.take(**screen.send(:chat_context)), 'Duplicate chat')
        end
        assert_equal(reason, wait.action, 'Local input cancelled the existing refresh or exit')
      end
    end
    report('Spectating host: race shortcuts and exactly one chat while bot actions refresh the form')
  end
end

DuckHostObservationInput.new.run
