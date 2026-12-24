require_relative 'game_event_presenter'
require_relative "network_task"
require_relative "game_bots"
require_relative "game_participants"
require_relative "game_repository"
require_relative "game_layout"
require_relative "game_sync"
require_relative "game_simulation"
require_relative "game_rules"
require_relative "game_sounds"
require_relative "game_event_presentation"
require_relative "game_chat_commands"
require_relative "game_history_navigation"
require_relative "local_history_timeline"
require_relative "game_shortcut_bindings"
require_relative "room_presentation"
require_relative "participant_menu"
require_relative "network_errors"
require_relative "game_session_clock"
require_relative "game_duration"
require_relative "game_session_runner"
require_relative "presentation_replay"
require_relative "game_background_presentation"
require_relative "game_background_policy"
require_relative "board_preferences"
require_relative "game_sound_output"

require_relative "game_room_localization"

class GameScreen
  using GameRoomLocalization::Translations
  TIMER_INTERVAL = 0.05

  def initialize(
    program:,
    repository:,
    game:,
    session:,
    table:,
    table_owner:,
    room_snapshot_provider:,
    synchronizer:,
    invite_online: nil,
    invite_contacts: nil,
    membership_tracker: nil,
    game_status_changed: nil,
    statistics_observer: nil,
    completion_observer: nil,
    activity_repository: nil,
    game_name: nil,
    send_chat: nil,
    layout: nil,
    manage_computer: nil,
    manage_observer: nil,
    manage_teams: nil,
    save_table_history: nil,
    save_recording: nil,
    save_game: nil,
    edit_options: nil,
    abort_game: nil,
    leave_table: nil,
    question_reports: nil,
    game_services: {}
  )
    @layout = layout
    @manage_computer = manage_computer
    @manage_observer = manage_observer
    @manage_teams = manage_teams
    @save_table_history = save_table_history
    @save_recording = save_recording
    @save_game = save_game
    @edit_options = edit_options
    @abort_game = abort_game
    @leave_table = leave_table
    @question_reports = question_reports
    @program = program
    @presentation_ui_thread = Thread.current
    @layout.form.game_room_program = program if @layout != nil
    @repository = repository
    @game = game
    if game.respond_to?(:trick_speech_preferences=) && program.class.respond_to?(:normalized_settings)
      game.trick_speech_preferences = program.class.method(:normalized_settings)
    end
    @game_services = game_services
    @session = session
    @table = table
    @table_owner = table_owner
    @room_snapshot_provider = room_snapshot_provider
    @synchronizer = synchronizer
    @invite_online = invite_online
    @invite_contacts = invite_contacts
    @membership_tracker = membership_tracker
    @game_status_changed = game_status_changed
    @statistics_observer = statistics_observer
    @completion_observer = completion_observer
    @activity_repository = activity_repository
    @game_name = game_name || ->(id) { id.to_s }
    @send_chat = send_chat
    initialize_view_state
    attach_table_layout(@layout) if @layout != nil
    @chat_sends = GameRoomUI::ChatSendBuffer.new
    @clear_chat_after_action = false
    @history_navigator = GameRoomHistory::Navigator.new
    @hidden_submissions = HiddenSubmissions::Vault.new(
      HiddenSubmissions::ProgramStorage.new(@program)
    )
    @random_source = GameRoomRandom::LocalSecureSource.new
  end

  def initialize_view_state
    @room_snapshot = nil
    @surface_state = {}
    prepare_board_preferences
    @selected_surface_action = nil
    @focus_location = [:game, 0]
    @surface_identity = nil
    @pending_event_ids = []
    @new_session_id = nil
    @automatic_recovery_pending = false
    @focus_new_game = false
    @pending_signal_received_at = nil
    @suppress_surface_focus = false
    @latest_wait_replay = nil
    @rules_shortcut_snapshot = nil
    @activity_entries = nil
    @last_game_payload = nil
    @pending_runner_payload = nil
    @chat_text = ""
    @chat_index = 0
    @chat_check = 0
    @chat_control = nil
  end
  private :initialize_view_state

  def prepare_board_preferences
    @board_preferences = GameRoomBoardPreferences.new(@program, @game)
    @game.board_presentation_preferences = @board_preferences.values
  end
  private :prepare_board_preferences

  def attach_table_layout(layout)
    @layout = layout
    if layout != nil
      layout.form.game_room_program = @program
      # The waiting-room refresh may have announced a last activity between
      # uncovering the window and adopting this prestarted game screen.
      if event_presenter.last_seen_activity_id != nil
        event_presenter.last_seen_activity_id = [event_presenter.last_seen_activity_id.to_i, layout.activity_cursor.to_i].max
      end
      initial_view = layout.snapshot
      @focus_location = initial_view.focus_location
      @chat_control = @layout.chat
      @chat_text = initial_view.chat_text
      @chat_index = initial_view.chat_index
      @chat_check = initial_view.chat_check
      if @layout.session_id == @repository.session_id(@session)
        @surface_state = initial_view.surface_state
        @surface_identity = initial_view.surface_identity
      else
        @focus_new_game = true
      end
    end
  end

  # Called on the active UI without a layout/client when a match starts behind
  # native Messages. The normal screen later adopts this exact presentation.
  def start_covered_session(covered:, activity_cursor:)
    @runner_covered = covered
    start_sound_output
    # Restoring a saved match must not announce its archived moves again.
    event_presenter.last_seen_event_id = @session["__event_id_base"].to_i
    event_presenter.last_seen_activity_id = activity_cursor
    start_game_client if @game.background_client?
    start_session_runner
    self
  end

  def close_covered_session
    @program.background_music.leave_game(event_presenter) if @program.respond_to?(:background_music)
    stop_session_runner
    event_presenter.event_presentation&.close
    @game_client&.close
    @sound_output&.close
  end

  def table_activity_cursor; event_presenter.last_seen_activity_id; end

  private def save_current_game(replay)
    return false if @game_client&.respond_to?(:prepare_save) && !@game_client.prepare_save(replay, context: action_context)

    confirmed_replay = nil
    saved = @save_game&.call(@table, @session, @game) { |saved_replay| confirmed_replay = saved_replay }
    @game_client.save_finished(saved == true) if @game_client&.respond_to?(:save_finished)
    if saved == true && confirmed_replay && @game_client&.respond_to?(:game_saved)
      @game_client.game_saved(confirmed_replay, Session.name)
    end
    saved
  end

  def run
    start_sound_output
    return :back unless start_game_client
    start_session_runner
    loop do
      signal_received_at = @pending_signal_received_at
      using_cached_payload = false
      snapshot_started_at = monotonic_time
      log_signal_timing("snapshot_started", signal_received_at)
      presentation_only = @presentation_refresh_requested && @last_game_payload != nil
      @presentation_refresh_requested = false
      payload = presentation_only ? @last_game_payload : nil
      payload = fetch_game_payload unless presentation_only || @synchronizer.waiting?
      log_signal_timing(
        "snapshot_finished",
        signal_received_at,
        stage_started_at: snapshot_started_at
      )
      if payload && payload.first == :new_session
        @new_session_id = payload.last
        return :back if switch_to_new_session == false
        next
      end
      if payload == nil
        # nil from the network boundary means an unavailable read, NOT a
        # confirmed room closure. Keep the last complete projection.
        @automatic_recovery_pending = true
        @synchronizer.request_recovery!(delay: GameRoomSync::ERROR_BACKOFF) if !@synchronizer.recovery_pending?
        if @last_game_payload == nil
          event = self.class.wait_for_connection(@synchronizer, program: @program,
            leave_table: -> { @leave_table&.call(@table) })
          next if event == nil
          return :left_table if event.kind == :left_table
          return :room_closed if event.kind == :closed
          if event.kind == :game_started
            @new_session_id = event.session_id
            return :back if switch_to_new_session == false
          end
          next
        end
        payload = @last_game_payload
        using_cached_payload = true
      elsif payload[0] == nil || payload[1] == nil
        return :room_closed
      else
        @last_game_payload = payload
        @automatic_recovery_pending = false if !@synchronizer.recovery_pending?
      end

      snapshot, next_room_snapshot, next_activity_entries = payload
      present_session_membership(next_room_snapshot.members)
      @room_snapshot = next_room_snapshot
      @activity_entries = next_activity_entries.to_a
      @session = snapshot.session
      @table_owner = @session["__table_owner"] if @session["__table_owner"]
      return :game_aborted if @session["__aborted"]
      replay_started_at = monotonic_time
      replay = @game.replay(@session, snapshot.events, @repository)
      departed_players = using_cached_payload ? [] : departed_players_for_replacement(replay, next_room_snapshot)
      next if !departed_players.empty? && replace_departed_players(departed_players)
      @statistics_observer&.call(@session, replay) unless using_cached_payload
      @completion_observer&.call(@session,replay,snapshot.events) if replay.finished? && !using_cached_payload
      @game_client.update_table_control(@session) if @game_client&.respond_to?(:update_table_control)
      @game_client&.before_wait(replay, Session.name) unless @game.paced_event_presentation?
      synchronize_table_status(replay) if !using_cached_payload && !@session_runner
      log_signal_timing(
        "replay_finished",
        signal_received_at,
        stage_started_at: replay_started_at
      )
      process_new_table_activity
      process_new_events(replay, signal_received_at: signal_received_at, source_events: snapshot.events)
      @pending_signal_received_at = nil
      verify_pending_move(replay) unless using_cached_payload

      if !@session["__frozen"] && !replay.finished? && !using_cached_payload && perform_automatic_action(replay)
        @suppress_surface_focus = true
        next
      end
      @game_client&.after_events(replay, Session.name, context: action_context)
      revision = @repository.events_revision(snapshot.events)
      action = @game_client&.respond_to?(:pending_screen_action) ? @game_client.pending_screen_action(replay) : nil
      action ||= wait_for_action(replay, revision)
      if @latest_wait_replay != nil
        replay = @latest_wait_replay
        @latest_wait_replay = nil
      end

      case action
      when :queued_game_action
        submit_pending_move
        @suppress_surface_focus = true
      when :game_action
        accepted = submit_action(replay)
        clear_chat_draft(receipt: @chat_submission) if accepted && @clear_chat_after_action
        @chat_submission = nil
        @clear_chat_after_action = false
        @suppress_surface_focus = true
      when :new_session
        return :back if switch_to_new_session == false
      when :rules
        show_game_rules(replay)
      when :save_table_history
        save_presented_history(replay)
      when :toggle_round_pause
        status = network_task(_("Pause between rounds"), ui: :none) do
          @session_runner.toggle_round_pause(session: @session, replay: replay)
        end
        speak(_("You can pause only between rounds.")) if status == :unavailable
        @suppress_surface_focus = true
      when :save_game
        if GameRoomTournamentMarker.present?(@table, @session)
          speak(_("Tournament games cannot be saved or resumed from a saved game."))
          @suppress_surface_focus = true
          next
        end
        surface = @layout&.surface
        if surface.respond_to?(:save_game_error) && (error = surface.save_game_error)
          speak(error)
          @suppress_surface_focus = true
          next
        end
        return :saved if save_current_game(replay)
        @suppress_surface_focus = true
      when :edit_options, :edit_teams
        edit_table_configuration(action)
      when :abort_game
        return :game_aborted if @abort_game&.call(@table, @session)
        @suppress_surface_focus = true
      when :invite_online
        @invite_online&.call(@table)
      when :invite_contacts
        @invite_contacts&.call(@table)
      when :add_bot, :remove_bot, :bot_difficulty
        @manage_computer&.call(@table, action, @selected_participant)
        @room_snapshot = nil
        @activity_entries = nil
        @suppress_surface_focus = true
      when :observe_next_game, :play_next_game
        updated_room = @manage_observer&.call(@table, action)
        @room_snapshot = updated_room if updated_room != nil
        @suppress_surface_focus = true
      when :make_observer, :make_player, :transfer_master, :replace_player, :restore_player, :close_table
        updated_room = @manage_observer&.call(@table, action, @selected_participant)
        return :room_closed if updated_room == :closed
        @room_snapshot = updated_room if updated_room
        @activity_entries = nil
        @suppress_surface_focus = true
      when :restart
        return :restart
      when :chat
        submit_chat
        @suppress_surface_focus = true
      when :voice
        @program.show_table_voice(@layout&.voice_button&.voice_table || @table)
        @suppress_surface_focus = true
      when :back
        # The confirmation is a covered view, not a departure. Keep the
        # runner, realtime client and presentation alive until leaving succeeds.
        if @leave_table
          unless leave_with_handoff
            @suppress_surface_focus = true
            next
          end
          stop_pending_speech
          return :left_table
        end
        stop_pending_speech
        return :back
      when :room_closed
        stop_pending_speech
        return action
      when :refresh
        @suppress_surface_focus = true
        next
      when :presentation_refresh
        # Repaint a local playback step from the already received snapshot.
        # Ending a sound is not a reason to send a new network request.
        @presentation_refresh_requested = true
        @suppress_surface_focus = true
        next
      end
    end
  ensure
    close_game_runtime
  end

  private def close_game_runtime
    @program.background_music.leave_game(event_presenter) if @program.respond_to?(:background_music)
    @chat_sends&.clear
    @layout&.computer_changes&.clear
    clear_pending_moves
    stop_session_runner
    @layout&.form&.clear_game_room_background_help
    @layout.form.game_room_background_help_enabled = false if @layout
    event_presenter.event_presentation&.close
    @game_client&.close
    @layout&.begin_bindings
    @layout.game_client = nil if @layout
    @sound_output&.close
  end

  # Used only when a screen has not received its first valid snapshot yet.
  # Timers consume existing recovery wake-ups; they never poll the server.
  def self.wait_for_connection(synchronizer, program: nil, leave_table: nil)
    leave = Button.new(_("Leave table"))
    form = GameSurfaces::RefreshAwareForm.new([leave], program: program, quiet: true)
    result = nil
    leave.on(:press) do
      if leave_table&.call
        result = GameRoomSync::Event.new(kind: :left_table)
        form.resume
      end
    end
    form.cancel_button = leave
    form.add_timer(FormTimer.new(TIMER_INTERVAL, repeat: true) do
      event = synchronizer.next_event
      if event != nil
        result = event
        form.resume_for_refresh
      end
    end)
    form.wait
    result
  end

  private

  def leave_with_handoff
    if @game_client&.respond_to?(:outgoing_referee?) && @game_client.outgoing_referee?
      @leave_table.call(@table) { |owner, current| @game_client.await_successor(owner, current) }
    else
      @leave_table.call(@table)
    end
  end

  def save_presented_history(replay)
    if @save_recording && @game.recording_audio_kind
      @save_recording.call(@game_client)
    else
      @save_table_history&.call(combined_history_entries(replay), replay.players)
    end
    @suppress_surface_focus=true
  end

  def edit_table_configuration(action)
    callback = action == :edit_options ? @edit_options : @manage_teams
    callback&.call(@table)
    @room_snapshot = nil
    @activity_entries = nil
    @suppress_surface_focus = true
  end

  def start_sound_output
    return if @sound_output && GameRoomSoundOutput.current(@program).equal?(@sound_output)
    @sound_output = GameRoomSoundOutput.new(@program, audio_game: @game.audio_game?, covered: -> { table_presentation_covered? })
  end

  def start_session_runner
    return if @session_runner
    transport = @game_services[:transport]
    return unless @game.session_runner? && transport&.live_store?
    @session_runner = GameRoomSessionRunner.new(program: @program, transport: transport,
      repository: @repository, game: @game, session: @session, table: @table,
      owner: @table_owner, viewer: Session.name, room_snapshot_provider: @room_snapshot_provider,
      context: action_context, game_status_changed: @game_status_changed, statistics_observer: @statistics_observer,
      completion_observer: @completion_observer,
      tournament_presence: @game_services[:tournament_presence],
      activity_repository: @activity_repository, covered: @runner_covered || -> {
        GameRoomBackgroundPolicy.covered?(@presentation_ui_thread, program: @program, form: -> { @layout&.form })
      }).start
    @background_presentation = GameRoomBackgroundPresentation.attach(self,
      program: @program, runner: @session_runner, key: [@program.class, table_id, Session.name.to_s.downcase])
  end

  def stop_session_runner
    @background_presentation&.close
    @background_presentation = nil
    runner, @session_runner = @session_runner, nil
    return unless runner
    runner.close
    if runner.alive?
      EltenAPI::Tasks.run(title: _("Updating game"), ui: :none, cancellable: false, show_after: 5.0) { runner.join }
    end
  end

  # Invoked by the active native UI loop, NOT by the model worker. Do not
  # refresh controls, focus, input or local dialogs. A realtime client receives
  # copied durable state; its independent active-UI timer advances the engine.
  # The same event/activity cursors and sound queue are used before/after cover.
  def present_background_session(runner)
    @sound_output&.tick
    return if event_presenter.last_seen_event_id == nil
    packet = runner.presentation_snapshot
    if packet && !packet.equal?(@background_presented_snapshot)
      @background_presented_snapshot = packet
      data = GameRoomSnapshot.copy(packet)
      @background_timer_data = nil
      # Chat/activity has its own cursor. An older worker packet cannot take
      # back a played turn, drive the realtime client or start an old timer.
      if older_background_game_snapshot?(data)
        process_new_table_activity(entries: data[:activity], background: true)
      else
        present_background_packet(data)
      end
    end
    event_presenter.event_presentation&.advance
    if @background_timer_data && !older_background_game_snapshot?(@background_timer_data)
      data = @background_timer_data
      clock = @action_clock ||= GameRoomSessionClock.new
      now = clock.public_send(@game.precise_action_clock? ? :now_f : :now, data[:session])
      announce_due_timers(data[:replay], now: now, session: data[:session])
      if @game.background_client?
        publish_runner_view(runner, data[:session], data[:replay], busy: event_presentation_busy?)
      end
    end
  end

  private def older_background_game_snapshot?(data)
    event_presenter.older_game_snapshot?(data[:session], data[:snapshot].events)
  end

  private def present_background_packet(data)
    if data[:session]['__aborted']
      event_presenter.cancel_presentation(data[:session])
      @program.background_music.leave_game(event_presenter) if @program.respond_to?(:background_music)
    end
    present_session_membership(data[:members])
    if @game.background_client? && !data[:session]["__aborted"]
      start_game_client(session: data[:session], owner: data[:session]["__table_owner"] || @table_owner)
      @game_client.update_table_control(data[:session]) if @game_client&.respond_to?(:update_table_control)
      @game_client&.before_wait(data[:replay], Session.name) unless @game.paced_event_presentation?
    end
    process_new_table_activity(entries: data[:activity], background: true)
    if !data[:session]["__aborted"] && prepare_presentation_session(data[:session], background: true)
      @background_timer_data = data
      process_new_events(data[:replay], session: data[:session], background: true, source_events: data[:snapshot].events)
      @game_client&.before_wait(data[:replay], Session.name) if @game.background_client? && @game.paced_event_presentation?
    elsif data[:session]["__aborted"] && @game.background_client?
      @game_client&.close
    end
  end

  def background_session_closed
    @background_timer_data = nil
    event_presenter.cancel_presentation
    @program.background_music.leave_game(event_presenter) if @program.respond_to?(:background_music)
    @game_client&.close if @game.background_client?
    @sound_output&.close
  end

  def present_session_membership(members)
    return unless @membership_tracker
    # A suspended screen can resume with an old cached room payload. Keep the
    # same runner-owned projection for sounds in both foreground/background,
    # otherwise one real join could sound like join, leave, then join again.
    packet = @session_runner&.presentation_snapshot
    current = packet ? packet[:members] : members
    GameRoomSounds.play_all(@program, @membership_tracker.observe(current))
  end

  def publish_session_view(replay, surface)
    return unless @session_runner
    publish_runner_view(@session_runner, @session, replay,
      busy: event_presentation_busy? || connection_recovery_pending?, surface: surface)
    status = @session_runner.take_action_error(@session, replay)
    report_automatic_error(status, replay) if status
    error = @session_runner.take_error
    if error
      return announce_full_history if GameRoomNetworkErrors.history_full?(error)
      raise error unless GameRoomNetworkErrors.expected?(error) || GameRoomNetworkErrors.cancelled?(error)
      @automatic_recovery_pending = true
      @synchronizer.request_recovery!(delay: @session_runner.recovery_delay)
    end
  end

  private def report_automatic_error(status, replay)
    if @game_client&.respond_to?(:automatic_error)
      @game_client.automatic_error(status)
    elsif status == :local_storage_unavailable
      alert(@game.automatic_storage_error(replay))
    end
  end

  # A GUI frame publishes only its live draft. Rule options, clock, private
  # submissions and randomness belong to the independently validated action.
  private def publish_runner_view(runner, session, replay, busy:, surface: nil)
    context = GameRoomGames::ActionContext.new(local_data: @game_client&.context_data)
    runner.publish_view(session: session, replay: replay, busy: busy, context: context, surface: surface)
  end



  # Do not reconnect across an automatic realtime point submission.
  def recovery_allowed?(automatic_due)
    return true if connection_recovery_pending? || @new_session_id != nil

    !automatic_due
  end

  def normalized_game_shortcuts(shortcuts)
    GameRoomShortcutBindings.normalize(shortcuts)
  end

  def show_game_rules(replay)
    tips = @rules_shortcut_snapshot
    @rules_shortcut_snapshot = nil
    source = replay.finished? ? @room_snapshot&.table.to_h["game_options"] : @session["options"]
    options = @game.options_from_json(source)
    tips = @layout && GameRoomContextHelp.game_field_tips(@layout.game_help_fields) if tips == nil
    if tips && (settings = GameRoomParticipantMenu.personal_settings_entry(@game))
      tip = GameRoomContextHelp.shortcut_tip(settings.help_key, settings.label)
      tips = [*tips, tip].uniq
    end
    screen = GameRoomScreens::GameRules.new(@game.rule_book(options: options),
      program: @program, game_shortcuts: tips, audio_tutorial: @game.audio_tutorial_entries)
    if @layout&.form&.game_room_background_help_enabled
      screen.open_on(@layout.form)
    else
      screen.wait
    end
  end

  def bind_game_shortcuts(form, fields, shortcuts, &handler)
    GameRoomShortcutBindings.bind(form, fields, shortcuts, consume: method(:consume_game_shortcut_key), &handler)
  end

  def bind_history_navigation(form, &handler)
    GameRoomHistory.bind(form, &handler)
  end

  def consume_game_shortcut_key(key)
    getkeychar if key.to_s.length == 1 || key.to_s == "space"
    EltenAPI::KeyboardState.clear_current_frame if defined?(EltenAPI::KeyboardState)
  end

  def activate_game_shortcut(shortcut, surface = nil, replay: nil)
    case shortcut.kind
    when :announcement
      message = game_announcement_text(shortcut, replay)
      hand_id = shortcut.payload['hand_id']
      if hand_id && replay && @game && surface.respond_to?(:displayed_hand_cards)
        cards = surface.displayed_hand_cards(hand_id)
        if cards
          position = shortcut.payload['hand_position']
          if position
            message = cards[position - 1]&.label || message
          else
            message = @game.displayed_hand_announcement(replay, Session.name, cards: cards, hand_id: hand_id) || message
          end
        end
      end
      speak(message) if !message.to_s.empty?
      nil
    when :grid_preview
      show_shortcut_grid(shortcut, replay)
    when :browse
      browse_shortcut_choices(shortcut)
      nil
    when :number_input
      number_shortcut_action(shortcut)
    when :choice
      choice_shortcut_action(shortcut)
    when :staged_form
      staged_form_shortcut_action(shortcut, replay)
    when :form
      form_shortcut_action(shortcut)
    when :action
      GameSurfaces::Action.new(
        kind: shortcut.action_kind,
        name: shortcut.action_name,
        payload: shortcut.payload,
        source: "shortcut:#{shortcut.key}"
      )
    when :surface
      return nil if surface == nil || !surface.respond_to?(:handle_command)

      payload = shortcut.payload
      if @layout&.form&.game_room_pending_operation && %w[navigate_playable_card navigate_playable_tile].include?(shortcut.action_name.to_s)
        payload = payload.merge("auto_action" => nil, "auto_card_id" => nil)
      end
      result = surface.handle_command(shortcut.action_name, payload)
      return result if result.is_a?(GameSurfaces::Action)

      if result && @board_preferences && @board_preferences.remember(shortcut.action_name, @board_view_spec, surface.state)
        @game.board_presentation_preferences = @board_preferences.values
        return :inline_refresh if shortcut.action_name == "toggle_player_labels"
      end

      result ? :surface_handled : nil
    else
      raise ArgumentError, "unsupported game shortcut kind: #{shortcut.kind}"
    end
  end

  def game_announcement_text(shortcut, replay)
    scope = shortcut.payload['duration_scope']
    return shortcut.message unless %w[game round].include?(scope)

    GameRoomDuration.text(scope, game: @game, replay: replay, session: @session,
      repository: @repository, now: @session && action_time)
  end

  # The first selection is a small public event. Once it has been accepted,
  # the game supplies the actual form. Cancelling that form returns to the
  # player list; cancelling the player list refreshes the replay if at least
  # one preparation event has already been sent.
  def staged_form_shortcut_action(shortcut, replay)
    current_replay = replay
    prepared = false
    loop do
      selection = choice_shortcut_action(shortcut)
      return prepared ? :inline_refresh : nil if selection == nil

      submitted = submit_inline_action(current_replay, selection, title: _("Preparing trade"))
      return prepared ? :inline_refresh : nil if submitted == nil

      current_replay, = submitted
      prepared = true
      @latest_wait_replay = current_replay
      form_shortcut = @game.staged_form_shortcut(shortcut, current_replay, Session.name, selection)
      return :inline_refresh if form_shortcut == nil

      result = form_shortcut_action(form_shortcut)
      return result if result != nil
    end
  end

  def refreshed_game_shortcut(shortcut, replay, viewer)
    return shortcut unless %i[announcement grid_preview].include?(shortcut.kind)

    normalized_game_shortcuts(@game.game_shortcuts(replay, viewer)).find do |candidate|
      candidate.key == shortcut.key && candidate.modifiers.to_a == shortcut.modifiers.to_a
    end || shortcut
  end

  def number_shortcut_action(shortcut)
    value_text = shortcut.default_value == nil ? "" : shortcut.default_value.to_i.to_s
    error_text = nil
    loop do
      # Announce the error with the reopened field, rather than interrupting
      # an alert as soon as focus returns. No dependency on speech duration.
      prompt = error_text == nil ? shortcut.prompt : "#{GameRoomContent.utf8(error_text)} #{GameRoomContent.utf8(shortcut.prompt)}"
      entered = number_shortcut_input(
        prompt,
        flags: EditBox::Flags::Numbers,
        text: value_text,
        escapable: true,
        select_all: !value_text.empty?
      )
      if entered == nil
        EltenAPI::KeyboardState.clear_current_frame if defined?(EltenAPI::KeyboardState)
        return nil
      end

      value_text = entered.to_s.strip
      value = Integer(value_text, 10) rescue nil
      if value != nil && shortcut.allowed_value?(value)
        return GameSurfaces::Action.new(
          kind: shortcut.action_kind,
          name: shortcut.action_name,
          payload: shortcut.payload.merge(shortcut.value_key => value),
          source: "shortcut:#{shortcut.key}"
        )
      end

      allowed = allowed_values_text(shortcut.allowed_values)
      message = shortcut.invalid_message.to_s
      message = _("This value is not allowed.") if message.empty?
      error_text = _("%{message} Allowed values: %{values}.") % {message: message, values: allowed}
    end
  end

  # One native form owns the initial focus. The host's input_text focuses
  # both in EditBox's constructor and explicitly, announcing the same field
  # twice. Keep this local to game number prompts; do not patch host controls.
  def number_shortcut_input(prompt, flags:, text:, escapable:, select_all:)
    opened = false
    dialog_open
    opened = true
    field = EditBox.new(GameRoomContent.utf8(prompt), type: flags, text: text, quiet: true)
    field.select_all if select_all
    accept = Button.new(_("Select"))
    cancel = Button.new(_("Cancel"))
    form = GameRoomUI::Form.new([field], program: @program, quiet: true)
    form.accept_button = accept
    form.cancel_button = cancel if escapable
    entered = nil
    accept.on(:press) { entered = field.text; form.resume }
    cancel.on(:press) { form.resume }
    form.wait
    entered
  ensure
    dialog_close if opened
    EltenAPI::KeyboardState.clear_current_frame if defined?(EltenAPI::KeyboardState)
  end

  def choice_shortcut_action(shortcut)
    choices = shortcut.choices.to_a
    selected_index = GameRoomUI.choose_index(shortcut.prompt, choices.map(&:label), program: @program)
    result = choices[selected_index] unless selected_index.nil?
    return nil if result == nil

    GameSurfaces::Action.new(
      kind: shortcut.action_kind,
      name: shortcut.action_name,
      payload: { shortcut.value_key => result.value },
      source: "shortcut:#{shortcut.key}"
    )
  end

  # Reuse the same controls and visibility declarations as table options.
  # No network action is emitted until the entire proposal is submitted.
  def form_shortcut_action(shortcut)
    bindings = shortcut.fields.map do |definition|
      control = case definition.kind.to_sym
      when :integer
        field = EditBox.new(definition.label, type: EditBox::Flags::Numbers, text: definition.default.to_i.to_s, quiet: true)
        field.select_all
        field
      when :boolean
        CheckBox.new(definition.label, checked: definition.default == true)
      when :choice
        ListBox.new(definition.choices.map(&:label), header: definition.label,
          index: definition.choices.index { |choice| choice.value == definition.default } || 0, quiet: true)
      when :multiple_choice
        ListBox.new(definition.choices.map(&:label), header: definition.label, index: 0,
          flags: ListBox::Flags::MultiSelection, quiet: true)
      end
      [definition, control]
    end
    submit = Button.new(shortcut.submit_label || _("Send proposal"))
    cancel = Button.new(_("Cancel"))
    form = GameRoomUI::Form.new(bindings.map(&:last) + [submit, cancel], program: @program, quiet: true)
    form.accept_button = submit
    form.cancel_button = cancel
    read_values = lambda do
      bindings.to_h do |definition, control|
        value = case definition.kind.to_sym
        when :integer then control.text.to_s
        when :boolean then control.checked == true
        when :choice then definition.choices[control.index.to_i]&.value
        when :multiple_choice then control.multiselections.map { |index| definition.choices[index]&.value }.compact
        end
        [definition.key.to_s, value]
      end
    end
    refresh_visibility = lambda do
      values = read_values.call
      bindings.each do |definition, control|
        @game.option_visible?(definition, values, normalize: false) ? form.show(control) : form.hide(control)
      end
    end
    bindings.each do |definition, control|
      control.on(definition.kind.to_sym == :boolean ? :change : :move) { refresh_visibility.call } if [:choice, :boolean].include?(definition.kind.to_sym)
    end
    refresh_visibility.call
    result = nil
    submit.on(:press) do
      values = read_values.call
      result = bindings.select { |definition, _control| @game.option_visible?(definition, values, normalize: false) }.to_h { |definition, _control| [definition.key.to_s, values[definition.key.to_s]] }
      form.resume
    end
    cancel.on(:press) { form.resume }
    form.wait
    EltenAPI::KeyboardState.clear_current_frame if defined?(EltenAPI::KeyboardState)
    return nil if result == nil
    GameSurfaces::Action.new(kind: shortcut.action_kind, name: shortcut.action_name, payload: shortcut.payload.merge(result), source: "shortcut:#{shortcut.key}")
  end

  def show_shortcut_grid(shortcut, replay)
    spec = shortcut.default_value
    interactive = spec.row_actions.to_a.any? || spec.move_actions.to_a.any?
    pending = @layout&.form&.game_room_pending_operation
    # Background help returns immediately; no caller would receive a later selection.
    if pending && interactive
      pending.reject_action
      return nil
    end
    surface = GameSurfaces.build(spec)
    back = Button.new(_("Back"))
    form = GameRoomUI::Form.new(surface.fields + [back], program: @program, quiet: true)
    form.extend(GameRoomLayout::ShortcutFormBehavior)
    form.cancel_button = back
    form.hide(back)
    back.on(:press) { form.resume }
    result = nil
    surface.on_action do |selection|
      next unless interactive
      next if @layout&.form&.game_room_pending_operation || @session&.fetch("__frozen", false) || event_presentation_busy?
      result = selection
      form.resume
    end
    announcements = spec.shortcuts.to_a
    if replay && @game
      announcements += @game.game_shortcuts(replay, Session.name).select { |key| key.kind == :announcement }
    end
    unless announcements.empty?
      raise ArgumentError, 'Grid inspection accepts announcement shortcuts only' unless announcements.all? { |key| key.kind == :announcement }
      announcements = announcements.uniq { |key| [key.key, key.modifiers] }
      bind_game_shortcuts(form, surface.fields, announcements) { |key| speak(game_announcement_text(key, replay)) }
    end
    if pending
      @layout.form.open_game_room_background_help(form)
    else
      form.wait
    end
    EltenAPI::KeyboardState.clear_current_frame if defined?(EltenAPI::KeyboardState)
    result
  end

  def browse_shortcut_choices(shortcut)
    pages = [shortcut, shortcut.alternate_page].compact
    position = 0
    indices = pages.map do |page|
      page.choices.index { |choice| page.default_value != nil && choice.value == page.default_value } || 0
    end
    list = ListBox.new(
      shortcut.choices.map(&:label),
      header: shortcut.prompt,
      index: indices.first,
      quiet: true
    )
    back_button = Button.new(_("Back"))
    form = GameRoomUI::Form.new([list, back_button], program: @program, quiet: true)
    form.cancel_button = back_button
    form.hide(back_button)
    back_button.on(:press) { form.resume }
    if pages.size == 2
      %i[key_left key_right].each_with_index do |key, destination|
        list.on(key) do
          next if position == destination || !GameRoomUI.modifiers_when_pressed(list, key, include_insert: true).empty?

          indices[position] = list.index
          position = destination
          page = pages[position]
          list.header = page.prompt
          list.options = page.choices.map(&:label)
          list.index = indices[position]
          list.focus
        end
      end
    end
    list.on(:select) do
      choice = pages[position].choices[list.index.to_i]
      children = choice&.value
      if children.is_a?(GameRoomGames::GameShortcut) && children.kind == :browse
        browse_shortcut_choices(children)
      elsif children.is_a?(Array) && !children.empty? && children.all? { |child| child.is_a?(GameRoomGames::ShortcutChoice) }
        nested = GameRoomGames::GameShortcut.new(key: shortcut.key, kind: :browse, label: choice.label, prompt: choice.label, choices: children)
        browse_shortcut_choices(nested)
      end
    end
    if @layout&.form&.game_room_pending_operation
      @layout.form.open_game_room_background_help(form)
    else
      form.wait
    end
    EltenAPI::KeyboardState.clear_current_frame if defined?(EltenAPI::KeyboardState)
  end

  def allowed_values_text(values)
    if values.is_a?(Range)
      return values.begin.to_s if values.begin == values.end
      return _("%{minimum} to %{maximum}") % { minimum: values.begin, maximum: values.end }
    end
    normalized = values.to_a.map(&:to_i).uniq.sort
    return normalized.first.to_s if normalized.length == 1

    continuous = normalized == (normalized.first..normalized.last).to_a
    return _("%{minimum} to %{maximum}") % {
      minimum: normalized.first,
      maximum: normalized.last
    } if continuous

    normalized.join(", ")
  end

  def submit_action(replay, intent: nil)
    previous_players = @session.fetch('__initial_players', []) + @session.fetch('__seat_changes', []).flat_map { |change| change['players'] }
    if GameRoomParticipants.includes?(previous_players, Session.name) && !GameRoomParticipants.includes?(replay.players, Session.name) &&
        !@game.moderator_action?(@selected_surface_action.to_h)
      @selected_surface_action = nil
      speak(_("You are observing the game."))
      return false
    end
    if @game_client && @game_client.action(@selected_surface_action.to_h, replay, Session.name)
      @selected_surface_action = nil
      return true
    end
    return false if event_presentation_busy? || (connection_recovery_pending? && !@session_runner)

    selection = @selected_surface_action
    @selected_surface_action = nil
    surface, surface_session = @layout&.surface, @layout&.session_id
    actor = selected_action_actor(selection, replay)
    if same_user?(actor, Session.name) && (message = @game.action_confirmation(selection, replay, actor))
      answer = GameRoomUI.choose_index(message, [_("No"), _("Yes")], program: @program, flags: ListBox::Flags::AnyDir)
      return false unless answer == 1 && @new_session_id.nil? && !@session['__frozen'] &&
        !connection_recovery_pending? && !event_presentation_busy?
    end
    if @session_runner
      result = submit_runner_action(replay, selection, actor, title: _("Sending action"), intent: intent)
      return false unless result
      @pending_event_ids = result.map { |event| @repository.event_id(event) }
      confirm_surface_action(surface, selection, session_id: surface_session)
      return true
    end
    status, plan = @game.action_for(
      selection,
      replay,
      actor,
      context: action_context
    )
    if status != :ok
      confirm_surface_action(surface, selection, session_id: surface_session, status: status)
      @game_client&.error(status)
      alert(@game.move_error_for(status, selection: selection, replay: replay, actor: Session.name))
      return false
    end

    recipients = game_recipients
    validate_action_plan!(plan)
    return false if !action_plan_fits_transport?(plan)
    inserted = network_task(_("Sending action")) do
      @repository.append_events(
        session: @session,
        sequence: @repository.next_sequence(@session, replay.accepted_events),
        events: plan.events,
        recipients: recipients,
        actor: actor,
        controller: !same_user?(actor, Session.name)
      )
    end
    return false if inserted == nil || inserted.empty?

    @pending_event_ids = inserted.map { |event| @repository.event_id(event) }
    confirm_surface_action(surface, selection, session_id: surface_session)
    true
  end

  def confirm_surface_action(surface, selection, session_id:, status: :ok)
    return unless surface && @layout&.surface.equal?(surface) && @layout.session_id == session_id &&
      @repository.session_id(@session) == session_id
    if status != :ok && @game_client&.respond_to?(:action_rejected)
      @game_client.action_rejected(selection.to_h, status)
    end
    changed = status == :ok ? surface.action_accepted(selection) : surface.action_rejected(selection, status)
    remember_layout_position if changed
  end

  def submit_inline_action(replay, selection, title: _("Sending assessment"))
    return nil if event_presentation_busy? || (connection_recovery_pending? && !@session_runner)

    actor = selected_action_actor(selection, replay)

    if @session_runner
      confirmed = nil
      inserted = submit_runner_action(replay, selection, actor, title: title) { |view| confirmed = view }
      return [confirmed, inserted] if inserted && confirmed
      return nil
    end

    status, plan = @game.action_for(
      selection,
      replay,
      actor,
      context: action_context
    )
    if status != :ok
      alert(@game.move_error_for(status, selection: selection, replay: replay, actor: Session.name))
      return nil
    end

    validate_action_plan!(plan)
    return nil if !action_plan_fits_transport?(plan)
    inserted = network_task(title) do
      @repository.append_events(
        session: @session,
        sequence: @repository.next_sequence(@session, replay.accepted_events),
        events: plan.events,
        recipients: game_recipients,
        actor: actor,
        controller: !same_user?(actor, Session.name)
      )
    end
    return nil if inserted == nil || inserted.empty?

    updated = @game.replay(@session, replay.accepted_events + inserted, @repository)
    unless GameRoomSessionContracts::ActionReceipt.accepted?(updated.accepted_events, inserted, @repository)
      alert(_("The game changed before your action was accepted. Please choose again."))
      return nil
    end
    [updated, inserted]
  end

  def submit_runner_action(replay, selection, actor, title:, intent: nil, &on_confirmed)
    layout, runner, session = @layout, @session_runner, intent ? intent.session : @session
    surface, surface_session = layout&.surface, layout&.session_id
    origin = WaitState.new(session: session, replay: replay, actor: Session.name.to_s.dup.freeze, membership: chat_membership)
    if connection_recovery_pending?
      defer_unsent_move(origin, selection, intent)
      return nil
    end
    begin
      @sending_game_move = [replay, selection]
      admission = @game.concurrent_session_input?(replay, replay, selection) ? :following : :write
      result = network_task(title, admit_move: admission) do
        next unless runner.equal?(@session_runner) && current_action_view?(layout, surface_session)
        next unless intent == nil || pending_move_current?(intent)
        runner.submit(session: session, replay: replay, selection: selection,
          actor: actor, controller: !same_user?(actor, Session.name), explain_rejection: true, &on_confirmed)
      end
    ensure
      @sending_game_move = nil
    end
    # A write can be valid in the old game without owning the next game's
    # draft, verification IDs, announcements or inline history.
    return nil unless result && current_action_view?(layout, surface_session)
    status, inserted, reason = result
    if status != :ok
      if status == :awaiting_confirmation
        @unconfirmed_move = intent || build_move_intent(origin, selection, @chat_submission)
        alert(_("No confirmation for this move yet. The game is checking the table; do not send it again."))
        return nil
      end
      if status == :not_yet_sent
        @automatic_recovery_pending = true
        @synchronizer&.request_recovery!(delay: reason)
        defer_unsent_move(origin, selection, intent)
        return nil
      end
      if status == :oversized_session_action
        alert(_("This action contains too much data and was not sent."))
        return nil
      end
      confirm_surface_action(surface, selection, session_id: surface_session, status: status)
      @game_client&.error(status)
      alert(reason || @game.move_error_for(status, selection: selection, replay: replay, actor: Session.name))
      return nil
    end
    inserted
  end

  def current_action_view?(layout, session_id)
    @layout.equal?(layout) && (!session_id || (layout.session_id == session_id && @repository.session_id(@session) == session_id))
  end

  def selected_action_actor(selection, replay)
    if same_user?(@table_owner, Session.name) && @game.moderator_action?(selection)
      replay.players.first
    else
      Session.name
    end
  end

  def start_game_client(session: @session, owner: @table_owner)
    id = @repository.session_id(session)
    return true if @game_client && @client_session_id == id
    if (error = @game.client_start_error(session))
      @game_client&.close
      @game_client = nil
      alert(error) unless @rejected_client_session == [id, error]
      @rejected_client_session = [id, error]
      return false
    end
    @rejected_client_session = nil
    @game_client&.close
    @game_client = @game.build_client(@program, **@game_services, presentation_busy: -> { event_presentation_busy? })
    @game_client.bind_table_context(private_table: @table['private'] == true) if @game_client.respond_to?(:bind_table_context)
    @client_session_id = id
    if @game_client.respond_to?(:bind_screen)
      @game_client.bind_screen(session_id: id, table_id: table_id,
        owner: owner, viewer: Session.name, members: -> { game_recipients })
    end
    @game_client == nil || !!@game_client.start
  end

  def switch_to_new_session
    requested_id = @new_session_id
    session = synchronized_network_task(_("Opening the new game"), complete: false) do
      # The wake-up is unvalidated and can name a valid but historical game.
      # Only the latest accepted projection may select the active session.
      # A mismatching ID still gets one fresh read to recover a missed start
      # behind stale native metadata. Failed reads retain the pending target.
      latest = @repository.session_for_table(@table)
      latest && @repository.session_id(latest) == requested_id ? latest :
        @repository.session_for_table(@table, force: true)
    end
    if session == nil
      @synchronizer.request_recovery!(delay: GameRoomSync::ERROR_BACKOFF) if @synchronizer.next_reconcile_at.infinite?
      return
    end
    if @repository.session_id(session) == @repository.session_id(@session)
      @new_session_id = nil
      return true
    end

    # A screen survives rematches, but its client belongs to one game session.
    # In particular Pong closes Communications at the final point and retains
    # match-scoped packet/announcement counters. Never reopen that old channel.
    # Wait for a confirmed new session before disposing the current client.
    if @client_session_id != @repository.session_id(session)
      @game_client&.close
      @game_client = nil
    end
    @session = session
    @new_session_id = nil
    prepare_presentation_session(session)
    @presentation_refresh_requested = false
    @automatic_recovery_pending = false
    @focus_new_game = true
    @synchronizer.update_session(@repository.session_id(session), discard_pending: true).synchronized!
    @surface_state = {}
    @selected_surface_action = nil
    clear_pending_moves
    @focus_location = @layout&.focus_location || [:game, 0]
    @surface_identity = nil
    @pending_event_ids = []
    @suppress_surface_focus = false
    @latest_wait_replay = nil
    @rules_shortcut_snapshot = nil
    @last_game_payload = nil
    @pending_runner_payload = nil
    @clear_chat_after_action = false
    @history_navigator = GameRoomHistory::Navigator.new
    start_game_client
  end

  # Membership-only notifications must wake the outer replacement task in
  # realtime games too. Never perform a server write in the UI callback, nor
  # replace someone for a lost Communications connection or a covered window.
  def departed_players_for_replacement(replay, room)
    return [] if @session_runner
    GameRoomExecutionPolicy.departed_players(game: @game, replay: replay, session: @session,
      players: @repository.players_for(@session), members: room&.members, owner: @table_owner,
      viewer: Session.name, transport: @game_services[:transport])
  end

  def fetch_game_payload
    prepared, @pending_runner_payload = @pending_runner_payload, nil
    if prepared && runner_payload_allowed?(prepared.first.session)
      current = @session_runner.ready_presentation_snapshot
      return prepared if current && current.session == prepared.first.session
    end

    network_task(_("Updating game"), ui: refresh_input_ui, admit_move: true,
      silent: @automatic_recovery_pending || @new_session_id != nil) do
      @synchronizer.synchronize(complete: @new_session_id == nil) do
        room = @room_snapshot || @room_snapshot_provider.call
        # Notifications carry persisted events. Only failed/uncertain reads
        # bypass local stack metadata; retain the complete room projection.
        begin
          snapshot = @repository.snapshot_for(@session, read_only: true,
            force_events: @automatic_recovery_pending && !@synchronizer.reconciled?)
        rescue GameRoomNetworkErrors::GamePaused
          # A covered/just-opened screen may have missed the rematch wake-up.
          # Retired moves must not become an empty replay of the old game.
          # Use the existing full session switch; never reuse its old client.
          latest = @repository.session_for_table(@table)
          latest_id = @repository.session_id(latest)
          raise unless latest_id.positive? && latest_id != @repository.session_id(@session)
          next [:new_session, latest_id]
        end
        activity = @activity_entries
        activity = nil if snapshot && snapshot.session['__game_boundary'] != @session['__game_boundary']
        [snapshot, room, activity || activity_entries_for(room)]
      end
    end
  end

  # A confirmed game-change notification need not queue two more Tasks reads
  # when the session worker has already read and validated that newer log.
  # Keep the FULL event log: accepted_events alone drops rejected/partial input
  # and is not the revision used by the notification/snapshot boundary.
  def prepared_runner_payload(after_revision)
    return nil unless @session_runner&.respond_to?(:ready_presentation_snapshot)
    packet = @session_runner.ready_presentation_snapshot
    return nil unless packet&.snapshot && packet.room && packet.replay
    return nil unless runner_payload_allowed?(packet.snapshot.session)
    return nil unless packet.session == packet.snapshot.session
    revision = @repository.events_revision(packet.snapshot.events)
    return nil unless revision != after_revision &&
      revision[0].to_i >= after_revision[0].to_i && revision[1].to_i >= after_revision[1].to_i

    GameRoomSnapshot.copy([packet.snapshot, packet.room, packet.activity])
  end

  def runner_payload_allowed?(session)
    # Metadata changes (including clock corrections, a new controller, a saved
    # game or a rematch) retain their established reconciliation path. A cheap
    # equality check is intentionally stricter than merely matching the ID.
    # Only the write-CAS token may differ for a newer, already verified log.
    @session_runner && !@session_runner.closed? &&
      session.reject { |key, _value| key == '__game_revision' } ==
      @session.reject { |key, _value| key == '__game_revision' } &&
      !session["__frozen"] && !session["__aborted"] && session["__control_ready"] != false &&
      !connection_recovery_pending? && @new_session_id == nil && @pending_event_ids.empty? &&
      !@layout&.form&.game_room_pending_operation
  end

  def replace_departed_players(players)
    network_task(_("Updating table"), ui: :none) do
      replaced = false
      players.each do |seat|
        current = @repository.snapshot_for(@session).session
        guard = @repository.control_change_guard(table: @table, game: @game, session: current, player: seat)
        replaced = @game_services[:transport].set_seat_controller(@table,
          session_id: @repository.session_id(@session), seat: seat, bot: true, control_guard: guard) || replaced
      end
      replaced
    end
  end

  def fetch_room_snapshot
    snapshot = @room_snapshot_provider.call
    return [:closed, nil, []] if snapshot == nil

    [:updated, snapshot, activity_entries_for(snapshot)]
  end

  def apply_room_snapshot(replay, snapshot, activity_entries)
    present_session_membership(snapshot.members)
    @room_snapshot = snapshot
    @table = snapshot.table
    @table_owner = @table["owner"] || @table["__insertion_user"]
    @layout.voice_button.voice_table = @table
    @activity_entries = activity_entries.to_a
    # Local board changes and transient read failures reuse the last game
    # snapshot. They must not roll back a newer room-only update.
    @last_game_payload = [@last_game_payload.first, snapshot, @activity_entries] if @last_game_payload
    process_new_table_activity
    @layout.update_users(room_user_items(replay), header: users_header)
    refresh_history_control(replay)
  end

  def remote_game_update(revision, force: false)
    latest = if force
      @repository.session_for_table(@table, force: true)
    else
      @repository.session_for_table(@table)
    end
    latest_id = @repository.session_id(latest)
    current_id = @repository.session_id(@session)
    # Recovery also resolves a previously unavailable start notification that
    # proved invalid: route the confirmed current ID through the normal switch
    # acknowledgement instead of leaving its untrusted target pending forever.
    return [:new_session, latest_id] if latest_id > 0 && (latest_id != current_id || @new_session_id != nil)
    return [:refresh, nil] if latest != nil && latest["__aborted"] != @session["__aborted"]
    return [:refresh, nil] if latest != nil && latest["__frozen"] != @session["__frozen"]
    return [:refresh, nil] if latest != nil && %w[__control_epoch __table_owner __control_ready].any? { |key| latest[key] != @session[key] }
    if latest != nil && %w[__clock_revision __server_started_at __clock_offset __frozen_at].any? { |key| latest[key] != @session[key] }
      return [:refresh, nil]
    end
    return [:refresh, nil] if @repository.event_revision(@session, known_revision: revision) != revision

    # An addressed draw can arrive after the public take without adding a
    # stack entry. Re-project it on the existing notification worker; public
    # revision equality does not mean the viewer's private data is unchanged.
    if GameRoomPrivateCards.enabled?(@session) && GameRoomPrivateCards.sharing_projection(@session['game'])
      snapshot = @repository.snapshot_for(@session)
      return [:refresh, nil] if snapshot && snapshot.session['__shared_draws'] != @session['__shared_draws']
    end

    [nil, nil]
  end

  def recover_game_update(revision)
    room_status, snapshot, activity_entries = fetch_room_snapshot
    return [room_status, snapshot, activity_entries, nil, nil] if room_status == :closed

    # This reads the native stack even when its locally advertised last_seq is
    # stale. It also finds a newer game if a prior opening attempt failed.
    remote_action, remote_session_id = remote_game_update(revision, force: !@synchronizer.reconciled?)
    remote_action = :refresh if remote_action == nil && @automatic_recovery_pending
    @automatic_recovery_pending = false
    [room_status, snapshot, activity_entries, remote_action, remote_session_id]
  end

  def room_user_items(replay)
    return [] if @room_snapshot == nil

    RoomPresentation.game_users(
      room: @room_snapshot, game: @game, replay: replay,
      players: replay.players, owner: @table_owner,
      controllers: @session.fetch("__controllers", {}),
      options: @game.options_from_json(replay.finished? ? @room_snapshot.table["game_options"] : @session["options"])
    )
  end

  def activity_entries_for(snapshot)
    return [] if snapshot == nil || @activity_repository == nil

    @activity_repository.entries_for(snapshot.table, viewer: Session.name)
  end

  def combined_history_entries(replay, read_only: false)
    game_entries = @game.history_entries_for_display(
      replay,
      Session.name,
      surface_state: @surface_state
    )
    local_entries = if @game_client&.respond_to?(:local_history_entries)
      @game_client.local_history_entries.to_a.map do |text|
        GameRoomHistory::Entry.new(text: text.to_s, category: :game)
      end
    else
      []
    end
    if @activity_repository == nil
      entries=game_entries.map do |entry|
        GameRoomHistory::Entry.new(text: entry.text.to_s, category: :game)
      end
      return merge_local_client_history(entries,local_entries)
    end

    entries = @activity_repository.merged_history_entries(
      game_entries: game_entries,
      game_events: replay.accepted_events,
      activity_entries: @activity_entries.to_a,
      game_name: @game_name,
      read_only: read_only
    )
    merge_local_client_history(entries,local_entries)
  end

  def merge_local_client_history(entries,local)
    unless @game_client.respond_to?(:chronological_local_history?) && @game_client.chronological_local_history?
      return local.empty? ? entries : entries+local
    end
    unless @local_timeline_client.equal?(@game_client)
      @local_timeline_client=@game_client
      @local_timeline=GameRoomHistory::LocalTimeline.new
    end
    @local_timeline.merge(entries,local)
  end

  def combined_history_items(replay)
    combined_history_entries(replay, read_only: true).map(&:text)
  end

  def refresh_history_control(replay)
    @layout.update_history(combined_history_items(replay))
  end

  # Clients publish a cheap revision when private, presentation-only history
  # changes independently of the durable game log. Consume it on the owning
  # form timer, never from a background client frame or by rebuilding the form.
  def refresh_local_client_history(replay)
    client = @game_client
    return unless client&.respond_to?(:local_history_revision) && @layout

    revision = client.local_history_revision
    return if @history_client.equal?(client) && @history_client_revision == revision

    refresh_history_control(replay)
    @history_client, @history_client_revision = client, revision
  end

  def process_new_table_activity(entries: @activity_entries, background: false)
    event_presenter.last_seen_activity_id = @layout.activity_cursor if !background && event_presenter.last_seen_activity_id == nil && @layout != nil
    event_presenter.process_table_activity(entries, viewer: Session.name,
      text: ->(entry) { @activity_repository&.text_for(entry, game_name: @game_name, global: false) })
    @layout.activity_cursor = event_presenter.last_seen_activity_id if !background && @layout != nil
  end

  def queue_chat_submission(control, message, session_id:)
    result = @chat_sends.enqueue(control, message: message, session_id: session_id,
      table: @table, actor: Session.name, membership: chat_membership)
    if result == :full
      @layout.form.game_room_pending_operation&.reject_action
    end
    result == :queued
  end

  def chat_membership
    transport = @game_services[:transport]
    transport.membership_token(table_id) if transport.respond_to?(:membership_token)
  end

  def chat_context
    {table_id: table_id, session_id: @repository.session_id(@session),
      actor: Session.name, membership: chat_membership}
  end

  def pending_chat_ready?
    return false unless @send_chat
    if @new_session_id
      @chat_sends.clear
      return false
    end
    @chat_sends.pending?(**chat_context) && !connection_recovery_pending?
  end

  # A normal turn owns one intention. Only moves the game expressly allows
  # across revisions (e.g. raises or UNO interceptions) may follow another.
  PENDING_MOVE_LIMIT = 8

  def move_admission_available?
    @session_runner && !@session['__frozen'] && !@session['__aborted'] &&
      @new_session_id == nil && !event_presentation_busy?
  end

  def capture_pending_move(wait, selection, chat_receipt: nil)
    return false unless move_admission_available?
    pending = [@pending_move_intent, *@following_move_intents].compact
    unresolved = @unconfirmed_move if connection_recovery_pending? && pending_move_current?(@unconfirmed_move)
    prior = @sending_game_move || (unresolved && [unresolved.replay, unresolved.selection]) ||
      (pending.first && [pending.first.replay, pending.first.selection])
    if prior
      # Holding Enter on the same displayed control does not represent a new
      # bid/card. Native edit receipts and the input device are UI metadata.
      key = move_payload_key(selection)
      return true if (@sending_game_move && move_payload_key(@sending_game_move.last) == key) ||
        (unresolved && move_payload_key(unresolved.selection) == key) ||
        pending.any? { |item| move_payload_key(item.selection) == key }
      return false if pending.size >= PENDING_MOVE_LIMIT ||
        !@game.concurrent_session_input?(prior.first, wait.replay, selection)
    end
    intent = build_move_intent(wait, selection, chat_receipt)
    if @pending_move_intent
      (@following_move_intents ||= []) << intent
    else
      @pending_move_intent = intent
    end
    true
  end

  def move_payload_key(selection)
    selection.to_h.reject { |key, _| key == 'source' || key.to_s.start_with?('_') }
  end

  def build_move_intent(wait, selection, chat_receipt)
    session, replay = wait.snapshot_for_move
    PendingMoveIntent.new(session: session, replay: replay, selection: GameRoomSnapshot.copy(selection),
      membership: wait.membership, actor: wait.actor, chat_receipt: chat_receipt).freeze
  end

  # Put only a provably unsent move back at the front. A transport exception
  # after append must be reconciled by the transport, never resubmitted here.
  def defer_unsent_move(origin, selection, intent)
    intent ||= build_move_intent(origin, selection, @chat_submission)
    return unless pending_move_current?(intent)
    (@following_move_intents ||= []).unshift(@pending_move_intent) if @pending_move_intent
    @pending_move_intent = intent
    unless @deferred_notice_intent.equal?(intent)
      @deferred_notice_intent = intent
      speak(_("Move queued until the connection is restored."))
    end
  end

  def clear_pending_moves
    @pending_move_intent = @following_move_intents = @deferred_notice_intent = nil
  end

  def pending_move_current?(intent)
    intent && @new_session_id == nil && !@session['__frozen'] && !@session['__aborted'] &&
      GameRoomParticipants.same?(intent.actor, Session.name) &&
      intent.membership.equal?(chat_membership) &&
      GameRoomSessionContracts::SessionIdentity.from_row(intent.session) ==
        GameRoomSessionContracts::SessionIdentity.from_row(@session)
  end

  def pending_move_ready?
    @unconfirmed_move = nil unless connection_recovery_pending?
    clear_pending_moves unless pending_move_current?(@pending_move_intent)
    @pending_move_intent && !connection_recovery_pending? && !event_presentation_busy?
  end

  def submit_pending_move
    intent, @pending_move_intent = @pending_move_intent, @following_move_intents&.shift
    return false unless pending_move_current?(intent)
    @selected_surface_action = intent.selection
    accepted = submit_action(intent.replay, intent: intent)
    clear_chat_draft(receipt: intent.chat_receipt) if accepted && intent.chat_receipt
    accepted
  end

  def submit_chat
    return unless pending_chat_ready? && @send_chat
    intent = @chat_sends.take(**chat_context)
    return unless intent

    receipt, message = intent.receipt, intent.message

    entry = network_task(_("Sending chat message"), ui: :none, admit_move: true) do
      @synchronizer.synchronize(complete: false) do
        next unless @new_session_id == nil && intent.current?(**chat_context)
        @send_chat.call(intent.table, message, @room_snapshot&.members.to_a, **intent.write_options)
      end
    end
    if entry == nil
      return
    end

    @activity_entries ||= []
    @activity_entries << entry if !@activity_entries.any? { |candidate| candidate.id.to_i == entry.id.to_i }
    @activity_entries.sort_by!(&:id)
    GameRoomSounds.play(@program, "chatmsg")
    text = @activity_repository&.text_for(entry, game_name: @game_name, global: false)
    speak(text, stop: false, break_sequence: false) if !text.to_s.empty?
    clear_chat_draft(receipt: receipt)
  ensure
    @chat_sends&.complete(intent, success: entry != nil) if intent
  end

  def clear_chat_draft(receipt: nil)
    if receipt
      return false unless receipt.clear_if_current(@chat_control, session_id: @layout&.session_id)
      @chat_text = @chat_control.text.to_s.dup
      @chat_index, @chat_check = @chat_control.index, @chat_control.check
      return true
    end
    @chat_text = ""
    @chat_index = 0
    @chat_check = 0
    if @chat_control != nil && receipt == nil
      @chat_control.set_text("")
      @chat_control.index = 0
      @chat_control.check = 0
    end
  end

  def stop_pending_speech
    send(:speech_stop) if respond_to?(:speech_stop, true)
  end

  def synchronize_table_status(replay)
    return if @game_status_changed == nil || !same_user?(@table_owner, Session.name)

    desired = replay.finished? ? "waiting" : "playing"
    return if @table["status"].to_s == desired

    updated = network_task(_("Updating table status"), ui: :none, silent: true) do
      @game_status_changed.call(@table, !replay.finished?)
    end
    return if !updated.is_a?(Hash)

    @table = updated
    @room_snapshot.table = updated if @room_snapshot != nil
  end

  def users_header
    count = @room_snapshot == nil ? 0 : @room_snapshot.participants.length
    _("Users at the table (%{count})") % { count: count }
  end

  def perform_automatic_action(replay)
    return false if @session_runner
    return false if event_presentation_busy?
    return false if @session["__frozen"]
    return false if connection_recovery_pending? || @new_session_id != nil
    return false if !@game.automatic_action_allowed?(
      replay,
      Session.name,
      table_owner: @table_owner
    )

    context = action_context
    automatic_actor = automatic_actor_for(replay)
    return false if automatic_actor.to_s.empty?

    selection = @game.automatic_action(replay, automatic_actor, context: context)
    return false if selection == nil
    automatic_actor = selected_action_actor(selection, replay) if @game.moderator_action?(selection)

    status, plan = @game.action_for(
      selection,
      replay,
      automatic_actor,
      context: context
    )
    if status != :ok
      Log.warning("ELTEN Game Room automatic action was rejected: #{@game.id}, #{status}")
      report_automatic_error(status, replay)
      return false
    end
    validate_action_plan!(plan)
    return false if !action_plan_fits_transport?(plan, silent: true)

    inserted = network_task(_("Preparing the next round")) do
      @repository.append_events(
        session: @session,
        sequence: @repository.next_sequence(@session, replay.accepted_events),
        events: plan.events,
        recipients: game_recipients,
        actor: automatic_actor,
        controller: !same_user?(automatic_actor, Session.name)
      )
    end
    if inserted == nil
      # Cancellation may happen before Tasks.run enters the operation block.
      # It must not strand an automatic transition either.
      if !@automatic_recovery_pending
        @automatic_recovery_pending = true
        @synchronizer.request_recovery!(delay: GameRoomSync::ERROR_BACKOFF)
      end
      return false
    end

    @pending_event_ids = inserted.map { |event| @repository.event_id(event) }
    true
  end

  def automatic_action_due?(replay)
    return false if @session_runner
    return false if event_presentation_busy?
    return false if @session["__frozen"]
    return false if connection_recovery_pending? || @new_session_id != nil
    return false if !@game.automatic_action_allowed?(
      replay,
      Session.name,
      table_owner: @table_owner
    )

    actor = automatic_actor_for(replay)
    return false if actor.to_s.empty?
    @game.automatic_action_due?(replay, actor, context: action_context)
  rescue StandardError => error
    Log.warning("ELTEN Game Room automatic-action deadline check failed: #{error.class}: #{error.message}")
    false
  end

  def action_context(session: @session, table_owner: @table_owner)
    GameRoomGames::ActionContext.new(
      session_id: @repository.session_id(session),
      table_id: table_id,
      hidden_submissions: @hidden_submissions,
      random_source: @random_source,
      server_random: session['__server_random'] == GameRoomServerRandom::VERSION,
      options: @game.options_from_json(session["options"]),
      table_owner: table_owner,
      local_data: @game_client&.context_data,
      now: (@action_clock ||= GameRoomSessionClock.new).public_send(@game.precise_action_clock? ? :now_f : :now, session)
    )
  end

  def action_time
    (@action_clock ||= GameRoomSessionClock.new).public_send(@game.precise_action_clock? ? :now_f : :now, @session)
  end

  def automatic_actor_for(replay)
    @game.automatic_actor(replay, Session.name, table_owner: @table_owner)
  end

  def game_recipients
    packet = @session_runner&.presentation_snapshot
    return packet[:members] if packet
    participants = if @room_snapshot == nil
      @repository.players_for(@session)
    else
      @room_snapshot.members
    end
    GameRoomParticipants.humans(participants)
  end

  def validate_action_plan!(plan)
    if !plan.is_a?(GameRoomGames::ActionPlan) || plan.events.to_a.empty?
      raise ArgumentError, "a successful game action must return an ActionPlan"
    end
  end

  def action_plan_fits_transport?(plan, silent: false)
    oversized = plan.events.to_a.find do |event|
      event["action"].to_s.length > GameRepository::MAX_ACTION_LENGTH ||
        event["value"].to_s.length > GameRepository::MAX_VALUE_LENGTH
    end
    return true if oversized == nil

    action = oversized["action"].to_s
    action_length = action.length
    value_length = oversized["value"].to_s.length
    Log.warning(
      "ELTEN Game Room rejected oversized event " \
      "game=#{@game.id} action=#{action} action_length=#{action_length} " \
      "action_limit=#{GameRepository::MAX_ACTION_LENGTH} value_length=#{value_length} " \
      "value_limit=#{GameRepository::MAX_VALUE_LENGTH}"
    ) if defined?(Log)
    alert(_("This action contains too much data and was not sent.")) if !silent
    false
  end

  def same_user?(first, second)
    GameRoomParticipants.same?(first, second)
  end

  def table_id
    (@table["__id"] || @table["id"]).to_i
  end

  def table_presentation_covered?
    return @session_runner.covered? if @session_runner
    return @runner_covered.call if @runner_covered
    defined?($currentthread) && $currentthread && @presentation_ui_thread &&
      !@presentation_ui_thread.equal?($currentthread)
  end

  def speak_table_automatically(message)
    return unless GameRoomBackgroundPolicy.speech?(@program, covered: table_presentation_covered?)
    speak(message, stop: false, break_sequence: false)
  end

  def event_presenter
    @event_presenter ||= GameRoomEventPresenter.new(
      game: -> { @game }, repository: -> { @repository }, program: -> { @program }, viewer: -> { Session.name },
      client: -> { @game_client }, surface_state: -> { @surface_state }, clock: -> { monotonic_time },
      covered: -> { table_presentation_covered? }, speech: ->(message) { speak_table_automatically(message) },
      trace: method(:log_signal_timing), session_changed: -> { @background_timer_data = nil }
    )
  end

  def event_presentation_busy?(*args, **options)
    event_presenter.event_presentation_busy?(*args, **options)
  end

  def prepare_presentation_session(*args, **options)
    event_presenter.prepare_presentation_session(*args, **options)
  end

  def process_new_events(*args, session: @session, **options)
    timer_now = (@action_clock ||= GameRoomSessionClock.new).now(session)
    event_presenter.process_new_events(*args, session: session, timer_now: timer_now, **options)
  end

  def present_game_event(*args, **options)
    event_presenter.present_game_event(*args, **options)
  end

  def present_turn_transition(*args, **options)
    event_presenter.present_turn_transition(*args, **options)
  end

  def present_initial_decision(*args, **options)
    event_presenter.present_initial_decision(*args, **options)
  end

  def present_required_decision(*args, **options)
    event_presenter.present_required_decision(*args, **options)
  end

  def present_game_result(*args, **options)
    event_presenter.present_game_result(*args, **options)
  end

  def event_replays_for(*args, session: @session, **options)
    event_presenter.event_replays_for(*args, session: session, **options)
  end

  def presentation_replay(*args, **options)
    event_presenter.presentation_replay(*args, **options)
  end

  def remember_turn_transition(*args, **options)
    event_presenter.remember_turn_transition(*args, **options)
  end

  def merge_turn_history!(*args, **options)
    event_presenter.merge_turn_history!(*args, **options)
  end

  def normalize_event_descriptions(*args, **options)
    event_presenter.normalize_event_descriptions(*args, **options)
  end

  def announce_due_timers(replay, now: action_time, session: @session)
    event_presenter.announce_due_timers(replay, now: now, session: session)
  end

  def verify_pending_move(replay)
    if @repository.respond_to?(:consume_recovered_events)
      recovered = @repository.consume_recovered_events(@session)
      unless recovered.empty?
        @pending_event_ids = (@pending_event_ids.to_a + recovered.map { |event| @repository.event_id(event) }).uniq
      end
    end
    return if @pending_event_ids.to_a.empty?

    accepted = GameRoomSessionContracts::ActionReceipt.accepted_ids?(replay.accepted_events, @pending_event_ids, @repository)
    alert(_("The game changed before your action was accepted. Please choose again.")) if !accepted
    @pending_event_ids = []
  end

  def network_task(title, ui: nil, silent: false, admit_move: false, &operation)
    return nil if @synchronizer&.waiting?

    task = GameRoomNetworkTask.new
    pending_table_id = table_id if @layout&.binding_generation.to_i > 0
    task.run(title, layout: @layout, table_id: pending_table_id, ui: ui,
      client: @game_client, runner: @session_runner,
      chat_admission: @send_chat != nil,
      move_admission: (admit_move == true || admit_move == :following) ? method(:move_admission_available?) : nil,
      announce_progress: admit_move == :write || admit_move == :following,
      before_close: -> { remember_layout_position }, &operation)
  rescue EltenAPI::Tasks::Cancelled
    @layout&.computer_changes&.clear
    @automatic_recovery_pending = true
    @synchronizer&.request_recovery!(delay: GameRoomSync::ERROR_BACKOFF)
    nil
  rescue StandardError => error
    @layout&.computer_changes&.clear
    if GameRoomNetworkErrors.history_full?(error)
      announce_full_history unless silent
      return nil
    end
    if error.is_a?(GameRoomSessionRunner::StaleView)
      @automatic_recovery_pending = true
      @synchronizer&.request_recovery!
      return nil
    end
    if error.is_a?(GameRoomNetworkErrors::GamePaused)
      # A confirmed save boundary can arrive between choosing and sending a
      # move. Refresh the pause, without reporting an outage or delaying 30s.
      @automatic_recovery_pending = true
      @synchronizer&.request_recovery!
      return nil
    end
    raise if !GameRoomNetworkErrors.expected?(error)

    @automatic_recovery_pending = true
    @synchronizer&.failed!(error)
    Log.warning("ELTEN Game Room network operation failed: #{error.class}: #{error.message}")
    if [:write, :following].include?(admit_move)
      transport = @game_services[:transport]
      return [:awaiting_confirmation, nil] if error.is_a?(GameRoomNetworkErrors::UncertainWrite) ||
        (transport.respond_to?(:pending_move_error) && transport.pending_move_error(table_id).equal?(error))
    end
    alert(_("The operation could not be completed. Please try again.")) if !silent
    nil
  ensure
    task&.close
  end

  def announce_full_history
    alert(_("This table's history is full. No further moves can be recorded here."))
  end

  def remember_layout_position(layout = @layout)
    snapshot = layout.snapshot
    @surface_state, @surface_identity = snapshot.surface_state, snapshot.surface_identity
    @focus_location = snapshot.focus_location
    @chat_text, @chat_index, @chat_check = snapshot.chat_text, snapshot.chat_index, snapshot.chat_check
  end

  def connection_recovery_pending?
    @automatic_recovery_pending || (@synchronizer != nil && @synchronizer.recovery_pending?)
  end

  def synchronized_network_task(title, ui: :none, complete: true, admit_move: false, &operation)
    network_task(title, ui: ui, silent: true, admit_move: admit_move) do
      @synchronizer.synchronize(complete: complete, &operation)
    end
  end

  def refresh_input_ui
    return :none if @chat_control == nil
    return :none if @focus_location.to_a[0]&.to_sym != :chat

    @chat_control
  end

  def monotonic_time
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  rescue Exception
    Time.now.to_f
  end

  def log_signal_timing(stage, signal_received_at, stage_started_at: nil, details: nil)
    return if signal_received_at == nil

    now = monotonic_time
    fields = [
      "ELTEN Game Room timing",
      "stage=#{stage}",
      "signal_to_stage_ms=#{((now - signal_received_at.to_f) * 1_000).round(1)}"
    ]
    if stage_started_at != nil
      fields << "stage_ms=#{((now - stage_started_at.to_f) * 1_000).round(1)}"
    end
    fields << details.to_s if details != nil && !details.to_s.empty?
    Log.debug(fields.join(" "))
  end

end

require_relative 'game_screen/input'
