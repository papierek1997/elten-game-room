require_relative '../game_room_localization'

class GameScreen
  WaitState = Struct.new(:replay, :revision, :action, :session, :membership, :actor, :local_refresh, keyword_init: true) do
    # Several quick offers from the same form need only one isolated view.
    # An inline acknowledgement can replace the displayed replay.
    def snapshot_for_move
      unless @move_replay.equal?(replay) && @move_session.equal?(session)
        @snapshot_for_move = GameRoomSnapshot.copy([session, replay])
        @move_replay, @move_session = replay, session
      end
      @snapshot_for_move
    end
  end
  WaitView = Struct.new(:layout, :silent_entry, :announce_finished_focus, :defer_finished_focus, keyword_init: true)
  PendingMoveIntent = Struct.new(:session, :replay, :selection, :membership, :actor, :chat_receipt, keyword_init: true)

  module Input
    using GameRoomLocalization::Translations
    private

    def wait_for_action(replay, revision)
      replay = event_presenter.event_presentation.visible_replay if event_presentation_busy? && event_presenter.event_presentation.visible_replay != nil
      wait = WaitState.new(replay: replay, revision: revision, session: @session,
        membership: chat_membership, actor: Session.name.to_s.dup.freeze)
      view = prepare_action_view(replay)
      layout = view.layout
      form = layout.form
      remember_position = -> { remember_layout_position(layout) }
      bind_wait_status(wait, layout, remember_position)
      bind_wait_shortcuts(wait, layout, remember_position)
      bind_wait_history(wait, layout, remember_position)
      bind_wait_participants(wait, layout, remember_position)
      bind_wait_restart(wait, layout, remember_position)
      layout.voice_button.on(:press) do
        next if wait.action
        remember_position.call
        wait.action = :voice
        form.resume
      end
      bind_wait_surface(wait, layout, remember_position)
      bind_wait_chat(wait, layout, remember_position)
      bind_wait_timer(wait, layout, remember_position)
      if pending_move_ready?
        wait.action = :queued_game_action
      elsif pending_chat_ready?
        wait.action = :chat
      elsif take_pending_computer(wait, layout)
        # Run the normal room mutation after the previous task has finished.
      elsif view.announce_finished_focus
        if view.defer_finished_focus
          layout.wait_without_announcement
        else
          speech_wait
          form.wait
        end
      elsif !view.silent_entry
        form.wait
      else
        layout.wait_without_announcement
      end
      loop do
        break if handle_wait_result(wait, layout)
        if wait.local_refresh
          wait.action = :presentation_refresh
          break
        end
        wait.action = nil
        if pending_move_ready?
          wait.action = :queued_game_action
        elsif pending_chat_ready?
          wait.action = :chat
        elsif take_pending_computer(wait, layout)
          # No extra key press is needed for an already accepted intention.
        else
          layout.wait_without_announcement
        end
      end
      @latest_wait_replay = wait.replay
      wait.action
    ensure
      @rules_shortcut_snapshot = if wait&.action == :rules && @layout != nil
        GameRoomContextHelp.game_field_tips(@layout.game_help_fields)
      end
    end

    def handle_wait_result(wait, layout)
      case wait.action
      when :inline_game_action then handle_inline_wait(wait, layout)
      when :check_signal then handle_signal_wait(wait, layout)
      when :room_refresh then handle_room_wait(wait, layout)
      when :recovery_refresh then handle_recovery_wait(wait, layout)
      else true
      end
    end

    def prepare_action_view(replay)
      user_items = room_user_items(replay)
      @game.board_presentation_preferences = @board_preferences.values
      @game.prepare_view(replay, Session.name, context: action_context)
      view_spec = @game.game_view_spec(replay, Session.name)
      @game_client.bind_surface_spec(view_spec.surface) if @game_client.respond_to?(:bind_surface_spec)
      @board_view_spec = view_spec.surface
      @surface_state = @board_preferences.restore(@board_view_spec, @surface_state)
      history_items = combined_history_items(replay)
      phase = replay.finished? ? :finished : :active
      final_status = _("This match has already been played.") if phase == :finished && GameRoomTournamentMarker.present?(@table, @session)
      finished_presentation_pending = finished_presentation_pending?(replay)
      own_table_controls = same_user?(@table_owner, Session.name) && !finished_presentation_pending
      @finished_at = phase == :finished ? (@layout&.phase == :active ? monotonic_time : @finished_at) : nil
      phase_changed = @layout != nil && (@layout.phase != phase || @focus_new_game == true)
      if @layout == nil
        @layout = GameRoomLayout::Screen.new(
          view_spec: view_spec, surface_state: @surface_state, history_items: history_items, user_items: user_items,
          users_header: users_header, chat_control: @chat_control,
          phase: phase,
          own_table: own_table_controls, final_status: final_status
        )
        @layout.form.game_room_program = @program
      else
        @layout.update(
          view_spec: view_spec, history_items: history_items, user_items: user_items,
          users_header: users_header, phase: phase,
          own_table: own_table_controls, final_status: final_status,
          surface_state: @surface_state, reset_surface: @surface_identity == nil,
          new_game: @focus_new_game == true
        )
      end
      @focus_new_game = false
      @layout.session_id = @repository.session_id(@session)
      @layout.game_client = @game_client
      layout = @layout
      layout.begin_bindings
      layout.back_button.label = _("Leave")
      layout.voice_button.voice_membership = @program.table_voice_membership if @program.respond_to?(:table_voice_membership)
      layout.voice_button.voice_table = @room_snapshot ? @room_snapshot.table : @table
      layout.activity_cursor = event_presenter.last_seen_activity_id
      @chat_control = layout.chat
      # New decision controls and Restart/Waiting must follow the event speech.
      # speech_wait queues their focus instead of cutting off the tile/result.
      room_focus_retained = phase_changed && [:chat, :history, :users].include?(layout.focus_location.to_a.first)
      base_finished_focus = phase_changed && phase == :finished && !room_focus_retained
      pending_finished_presentation = base_finished_focus && finished_presentation_pending
      session_id = @repository.session_id(@session)
      @deferred_finished_focus_session = session_id if pending_finished_presentation
      if @deferred_finished_focus_session == session_id && [:chat, :history, :users].include?(layout.focus_location.to_a.first)
        @deferred_finished_focus_session = nil
      end
      presentation_finished = phase == :finished && @deferred_finished_focus_session == session_id &&
        !finished_presentation_pending?(replay)
      @deferred_finished_focus_session = nil if presentation_finished || phase != :finished
      announce_finished_focus = base_finished_focus || presentation_finished || layout.decision_focus_changed?
      silent_entry = room_focus_retained || (@suppress_surface_focus && !announce_finished_focus)
      @suppress_surface_focus = false
      cursor_message = layout.take_cursor_announcement
      if !cursor_message.to_s.empty?
        speak(cursor_message, stop: false, break_sequence: false)
        silent_entry = true
      end
      surface = layout.surface
      surface.program = @program if surface.respond_to?(:program=)
      surface.sound_player = ->(name) { GameRoomSounds.play(@program, name) } if surface.respond_to?(:sound_player=)
      form = layout.form
      form.game_room_background_help_enabled = true

      WaitView.new(layout: layout, silent_entry: silent_entry, announce_finished_focus: announce_finished_focus,
        defer_finished_focus: pending_finished_presentation)
    end

    def bind_wait_status(wait, layout, remember_position)
      form = layout.form
      layout.bind_status_commands do |command|
        next if wait.action != nil
        remember_position.call
        @selected_surface_action = {"kind" => "command", "action" => command}
        wait.action = :game_action
        form.resume
      end
    end

    def bind_wait_shortcuts(wait, layout, remember_position)
      surface = layout.surface
      form = layout.form
      shortcuts = normalized_game_shortcuts(@game.game_shortcuts(wait.replay, Session.name))
      shortcuts += @game_client.local_shortcuts if @game_client&.respond_to?(:local_shortcuts)
      reports = @question_reports if @game.respond_to?(:reportable_question)
      if reports
        reports.observe(@repository.session_id(@session), @game.reportable_question(wait.replay))
        shortcuts += reports.shortcuts
      end
      shortcuts = with_round_pause_shortcut(shortcuts, wait.replay)
      handle_shortcut = lambda do |shortcut|
        next if handle_round_pause_shortcut(shortcut, wait, form, remember_position)
        # A bookmark is local and instantaneous, even during a pending answer.
        # It must not resume the form, move focus or enter the move pipeline.
        if reports && shortcut.action_kind == "question_report"
          speak(reports.mark(shortcut.action_name))
          next
        end
        if @game_client&.respond_to?(:handle_local_shortcut) &&
            @game_client.handle_local_shortcut(shortcut, surface: surface)
          next
        end
        pending = form.game_room_pending_operation
        if pending
          next pending.reject_action unless pending.safe_shortcut?(shortcut) ||
            (pending.admits_move? && [:action, :surface].include?(shortcut.kind))
        else
          next if wait.action && !(input_waits_for_refresh?(wait) && [:action, :surface, :announcement, :browse, :grid_preview].include?(shortcut.kind))
        end
        next if event_presentation_busy? && ![:announcement, :browse, :grid_preview, :surface].include?(shortcut.kind)
        next if @session["__frozen"] && ![:announcement, :browse, :grid_preview, :surface].include?(shortcut.kind)

        active_shortcut = refreshed_game_shortcut(shortcut, wait.replay, Session.name)
        selection = activate_game_shortcut(active_shortcut, surface, replay: wait.replay)
        if active_shortcut.kind == :staged_form && @latest_wait_replay != nil
          # Preparing an offer has already committed a real event. Continue from
          # that confirmed revision; otherwise the wait's old replay overwrites
          # it and the executor correctly rejects the final proposal as stale.
          wait.replay = @latest_wait_replay
          wait.revision = @repository.events_revision(wait.replay.accepted_events)
          @latest_wait_replay = nil
        end
        if selection == :surface_handled
          if active_shortcut.payload["focus_surface"] == true
            field_index = surface.respond_to?(:command_field_index) ? surface.command_field_index : 0
            layout.focus_game(field_index: field_index || 0, silent: true)
          end
          remember_position.call
          refresh_history_control(wait.replay) if @game.history_presentation_depends_on_surface_state?
          next
        end
        if selection == :inline_refresh
          remember_position.call
          if pending
            refresh_history_control(wait.replay)
            next
          end
          wait.action = :refresh
          form.resume
          next
        end
        next if selection == nil || @session["__frozen"] || event_presentation_busy?

        remember_position.call
        next if queue_waiting_input(wait, layout, selection)
        @selected_surface_action = selection
        wait.action = :game_action
        form.resume
      end
      bind_game_shortcuts(form, layout.shortcut_fields, shortcuts, &handle_shortcut)
    end

    def with_round_pause_shortcut(shortcuts, replay)
      return shortcuts unless round_pause_shortcut_available?(replay)
      pause = GameRoomGames::GameShortcut.new(key: 'p', modifiers: [:shift], kind: :action,
        label: @session['__round_pause'] ? _("Resume the game") : _("Pause between rounds"),
        action_kind: 'round_pause', action_name: 'toggle')
      GameRoomShortcutBindings.with_contextual_action(shortcuts, pause)
    end

    def handle_round_pause_shortcut(shortcut, wait, form, remember_position)
      return false unless shortcut.action_kind == 'round_pause'
      return true if wait.action || form.game_room_pending_operation
      remember_position.call
      wait.action = :toggle_round_pause
      form.resume
      true
    end

    def round_pause_shortcut_available?(replay)
      return false unless @session_runner && same_user?(@table_owner, Session.name) && !replay.finished?
      return true if @session['__round_pause'] == true
      return false if @session['__frozen']
      @round_pause_view ||= GameRoomRoundPause.new(@repository)
      @round_pause_view.active?(game: @game, replay: replay, session: @session, now: action_context.now)
    end

    def bind_wait_history(wait, layout, remember_position)
      form = layout.form
      history = layout.history
      bind_history_navigation(form) do |operation, value|
        entries = combined_history_entries(wait.replay)
        message = @history_navigator.navigate(entries, operation, value, view: history,
          focused: form.fields[form.index.to_i].equal?(history))
        speak(message.to_s) if !message.to_s.empty?
      end
    end

    def bind_wait_participants(wait, layout, remember_position)
      form = layout.form
      pending_computer = ->(action, participant) {
        wait.replay.finished? && layout.computer_changes.enqueue(action, participant, **computer_change_context)
      }
      GameRoomParticipantMenu.bind(layout, available: -> do
        actions = [:rules, :leave]
        actions << :save_table_history if @save_table_history != nil
        actions << :save_game if @save_game != nil && same_user?(@table_owner, Session.name) &&
          !GameRoomTournamentMarker.present?(@table, @session)
        compatible = !@table.key?("__discovery_protocol") || @table["__discovery_protocol"].to_i >= GameRoomLiveSessionStore::CURRENT_DISCOVERY_PROTOCOL
        if compatible && same_user?(@table_owner, Session.name) && !@session["__frozen"]
          actions << :edit_options if wait.replay.finished? && @edit_options != nil
          if wait.replay.finished? && @manage_teams && @room_snapshot && @game.team_assignment(
              @game.options_from_json(@room_snapshot.table["game_options"]), players: @room_snapshot.game_participants)
            actions << :edit_teams
          end
          actions << :abort_game if !wait.replay.finished? && @abort_game != nil
        end
        actions << :invite_online if @invite_online != nil
        actions << :invite_contacts if @invite_contacts != nil
        if @manage_observer != nil
          actions.concat(GameRoomParticipantMenu.role_actions(room: @room_snapshot, viewer: Session.name, owner: @table_owner))
        end
        if @manage_computer != nil
          actions.concat(GameRoomParticipantMenu.management_actions(
            room: @room_snapshot, game: @game, active: !wait.replay.finished?, viewer: Session.name, owner: @table_owner
          ))
        end
        actions
      end, game: @game, options: @game.options_from_json(@session["options"]), room: -> { @room_snapshot },
        user_menu: ->(user) { @program.__send__(:usermenu, user) if wait.action == nil },
        pending_action: pending_computer,
        control: -> { {active: !wait.replay.finished?, players: @repository.players_for(@session),
          controllers: @session.fetch('__controllers', {}), session: @session, replay: wait.replay} },
        control_denied: ->(message) { alert(message) },
        settings: GameRoomParticipantMenu.settings_callback(@game, client: @game_client, program: @program),
        read_options: -> {
        source = wait.replay.finished? ? @room_snapshot&.table.to_h["game_options"] : @session["options"]
        speak(@game.table_options_announcement(@game.options_from_json(source)))
      }) do |requested, participant|
        if form.game_room_pending_operation
          if requested == :rules
            show_game_rules(wait.replay)
          elsif !pending_computer.call(requested, participant)
            form.game_room_pending_operation.reject_action
          end
          next
        end
        next if wait.action != nil

        remember_position.call
        @selected_participant = participant
        wait.action = requested == :leave ? :back : requested
        form.resume
      end
    end

    def computer_change_context
      transport = @game_services[:transport]
      chat_context.merge(owner: @table_owner,
        ownership: (transport.ownership_token(@table) if transport.respond_to?(:ownership_token)))
    end

    def take_pending_computer(wait, layout)
      layout.computer_changes.clear unless wait.replay.finished? && !@session['__frozen'] && @new_session_id == nil
      return false if connection_recovery_pending? || event_presentation_busy?
      command = layout.computer_changes.take(**computer_change_context)
      return false unless command

      wait.action, @selected_participant = command
      true
    end

    def bind_wait_restart(wait, layout, remember_position)
      form = layout.form
      layout.restart_button.on(:press) do
        next if wait.action != nil || !wait.replay.finished? || !same_user?(@table_owner, Session.name)
        next unless form.fields.include?(layout.restart_button) && !GameRoomTournamentMarker.present?(@table, @session)
        next if event_presentation_busy? || finished_presentation_pending?(wait.replay)
        next if @finished_at && monotonic_time - @finished_at < @game.restart_guard_seconds.to_f

        remember_position.call
        wait.action = :restart
        form.resume
      end
    end

    def bind_wait_surface(wait, layout, remember_position)
      surface = layout.surface
      form = layout.form
      back_button = layout.back_button
      if surface
        surface.on_action do |selection|
          shortcut = @game.surface_action_shortcut(selection, wait.replay, Session.name)
          if shortcut
            next if wait.action != nil || @session["__frozen"] || event_presentation_busy?
            next form.game_room_pending_operation.reject_action if form.game_room_pending_operation
            selection = activate_game_shortcut(shortcut, surface, replay: wait.replay)
            next if selection == nil || wait.action != nil
          end
          if selection['kind'] == 'surface' && selection['action'] == 'refresh'
            next if @session["__frozen"]
            remember_position.call
            # A local control change has already happened. Apply it after
            # the pending read unless a newer session or move takes priority.
            if form.game_room_pending_operation || wait.action
              wait.local_refresh = true
            else
              wait.action = :presentation_refresh
              form.resume_for_refresh
            end
            next
          end
          if form.game_room_pending_operation || input_waits_for_refresh?(wait)
            remember_position.call
            next if queue_waiting_input(wait, layout, selection)
          end
          next if wait.action != nil
          next if @session["__frozen"]
          next if event_presentation_busy?


          if selection["_stay_open"] == true
            remember_position.call
            @selected_surface_action = selection
            wait.action = :inline_game_action
            form.resume
          else
            remember_position.call
            @selected_surface_action = selection
            wait.action = :game_action
            form.resume
          end
        end
        @game_client.attach_view(form, surface) if @game_client.respond_to?(:attach_view)
      end
      back_button.on(:press) do
        next form.game_room_pending_operation.reject_action if form.game_room_pending_operation
        next if wait.action != nil
        if surface&.cancel_pending_action?
          surface.cancel_pending_action!
          remember_position.call
        else
          remember_position.call
          wait.action = :back
          form.resume
        end
      end
    end

    def bind_wait_chat(wait, layout, remember_position)
      surface = layout.surface
      form = layout.form
      chat = layout.chat
      chat.on_submit do
        pending = form.game_room_pending_operation

        remember_position.call
        submission = GameRoomChatCommands.interpret(@chat_text, surface)
        next if wait.action && !pending && !([:movement, :chat].include?(submission.kind) && input_waits_for_refresh?(wait))
        if submission.kind == :empty
          alert(_("Type a chat message first."))
        elsif submission.kind == :error
          alert(submission.message.to_s)
          clear_chat_draft
        elsif submission.kind == :chat && @send_chat == nil
          alert(_("Chat is not available."))
        elsif submission.kind == :chat
          queued = queue_chat_submission(chat, submission.text, session_id: layout.session_id)
          if queued && pending == nil && !wait.action
            wait.action = :chat
            form.resume
          end
        elsif submission.kind == :movement
          next if @session["__frozen"] || event_presentation_busy?
          receipt = GameRoomUI::ChatSubmission.capture(chat, session_id: layout.session_id)
          next if queue_waiting_input(wait, layout, submission.action, chat_receipt: receipt)
          @chat_submission = receipt
          @selected_surface_action = submission.action
          @clear_chat_after_action = true
          wait.action = :game_action
          form.resume
        end
      end
    end

    def input_waits_for_refresh?(wait)
      return false unless @session_runner
      return true if connection_recovery_pending? && (!wait.action || wait.action == :game_action)
      [:check_signal, :room_refresh, :refresh, :presentation_refresh, :recovery_refresh].include?(wait.action)
    end

    def queue_waiting_input(wait, layout, selection, chat_receipt: nil)
      pending = layout.form.game_room_pending_operation
      return false unless pending || input_waits_for_refresh?(wait)

      first = !@pending_move_intent
      if (!pending || pending.admits_move?) && capture_pending_move(wait, selection, chat_receipt: chat_receipt)
        if first && @pending_move_intent && connection_recovery_pending?
          @deferred_notice_intent = @pending_move_intent
          speak(_("Move queued until the connection is restored."))
        end
      elsif pending
        pending.reject_action
      else
        speak(_("This command was not performed. Another operation is in progress."))
      end
      true
    end

    def bind_wait_timer(wait, layout, remember_position)
      surface = layout.surface
      form = layout.form
      form.add_timer(FormTimer.new(TIMER_INTERVAL, repeat: true) do
        @sound_output&.tick
        next if form.game_room_pending_operation
        next if wait.action != nil
        if @pending_move_intent && pending_move_ready?
          wait.action = :queued_game_action
          form.resume_for_refresh
          next
        end

        presentation_changed = event_presenter.event_presentation&.advance
        tick_wait_client(form)
        refresh_local_client_history(wait.replay)
        announce_due_timers(wait.replay)
        publish_session_view(wait.replay, surface)
        automatic_due = automatic_action_due?(wait.replay)
        sync_event = @synchronizer.next_event(
          allow_recovery: recovery_allowed?(automatic_due)
        )
        local_action = if @session_runner || wait.replay.finished? || connection_recovery_pending? || event_presentation_busy? || presentation_changed
          nil
        else
          @game.automatic_surface_action(
            wait.replay,
            Session.name,
            surface: surface,
            context: action_context
          )
        end
        if local_action != nil && sync_event == nil
          remember_position.call
          @selected_surface_action = local_action
          wait.action = :game_action
          form.resume_for_refresh
          next
        end

        if sync_event&.kind == :closed
          wait.action = :room_closed
          form.resume_for_refresh
        elsif sync_event&.kind == :game_started
          remember_position.call
          @new_session_id = sync_event.session_id
          wait.action = :new_session
          form.resume_for_refresh
        elsif sync_event&.kind == :game_changed
          remember_position.call
          received_at = sync_event.received_at
          @pending_signal_received_at = received_at.is_a?(Numeric) ? received_at.to_f : monotonic_time
          log_signal_timing("signal_consumed", @pending_signal_received_at)
          # A LiveSessions wake-up only says that something may have changed.
          # Confirm the event revision before rebuilding the form so duplicate
          # or already-applied notifications stay invisible to the user.
          wait.action = :check_signal
          form.resume_for_refresh
        elsif sync_event&.kind == :table_changed
          remember_position.call
          wait.action = :room_refresh
          form.resume_for_refresh
        elsif sync_event&.kind == :recovery
          remember_position.call
          wait.action = :recovery_refresh
          form.resume_for_refresh
        elsif deferred_finished_presentation_ready?(wait.replay) || presentation_changed || @game_client&.refresh_due?
          remember_position.call
          wait.action = :presentation_refresh
          form.resume_for_refresh
        elsif automatic_due && !connection_recovery_pending?
          remember_position.call
          wait.action = :refresh
          form.resume_for_refresh
        end
      end)
    end

    def tick_wait_client(form)
      # Pong and Audio Ball already advance physics, networking and audio on
      # this form's dedicated timer. Keep the fallback for detached/finished
      # views, other games, and a client awaiting a new control projection.
      return if @game_client.respond_to?(:view_drives_tick?) && @game_client.view_drives_tick?(form)
      @game_client&.tick
    end

    def finished_presentation_pending?(replay)
      replay.finished? && @game_client&.respond_to?(:presentation_pending?) && @game_client.presentation_pending?
    end

    def deferred_finished_presentation_ready?(replay)
      replay.finished? && @deferred_finished_focus_session == @repository.session_id(@session) &&
        !finished_presentation_pending?(replay)
    end

    def handle_inline_wait(wait, layout)
      selection = @selected_surface_action
      @selected_surface_action = nil
      surface, surface_session = layout.surface, layout.session_id
      inline_result = submit_inline_action(wait.replay, selection)
      unless current_action_view?(layout, surface_session)
        wait.action = :refresh
        return true
      end
      if inline_result != nil
        previous_count = wait.replay.accepted_events.size
        wait.replay, inserted = inline_result
        newest_id = inserted.map { |event| @repository.event_id(event) }.max.to_i
        wait.revision = [wait.revision[0].to_i + inserted.length, [wait.revision[1].to_i, newest_id].max]
        if !inserted.empty?
          confirm_surface_action(surface, selection, session_id: surface_session)
          # The form stays open and its revision already includes this write.
          # A later feed may therefore have nothing to refresh. Present the
          # accepted events now through the same deduplicating path as a refresh.
          process_new_events(wait.replay)
          refresh_history_control(wait.replay)
          # Only our own field was updated inline. Another accepted change
          # in that receipt may affect a different answer or end the round.
          if wait.replay.accepted_events.size != previous_count + inserted.size
            wait.action = :refresh
            return true
          end
        end
      end
      false
    end

    def handle_signal_wait(wait, layout)
      if (payload = prepared_runner_payload(wait.revision))
        @pending_runner_payload = payload
        wait.action = :refresh
        return true
      end

      remote_action, remote_session_id = synchronized_network_task(
        _("Checking for game updates"),
        ui: refresh_input_ui, complete: false, admit_move: true
      ) do
        remote_game_update(wait.revision)
      end || [nil, nil]
      if remote_action == :new_session
        @new_session_id = remote_session_id
        wait.action = :new_session
        return true
      elsif remote_action == :refresh
        wait.action = :refresh
        return true
      end
      @pending_signal_received_at = nil
      false
    end

    def handle_room_wait(wait, _layout)
      room_status, snapshot, activity_entries, remote_action, remote_session_id = synchronized_network_task(
        _("Updating table"),
        ui: refresh_input_ui, complete: false, admit_move: true
      ) do
        room_update = fetch_room_snapshot
        # Replacing a participant and changing the master are table
        # notifications, not game moves. The persisted move revision can
        # stay unchanged while the hand, turn and permissions all change.
        # Consult the already received session projection as well; this
        # does not force another network read or rebuild for ordinary chat.
        room_update + (room_update.first == :updated ? remote_game_update(wait.revision) : [nil, nil])
      end || [:failed, nil, []]
      if room_status == :closed
        wait.action = :room_closed
        return true
      elsif room_status == :updated
        apply_room_snapshot(wait.replay, snapshot, activity_entries)
      end
      if remote_action == :new_session
        @new_session_id = remote_session_id
        wait.action = :new_session
        return true
      elsif remote_action == :refresh || (room_status == :updated && !departed_players_for_replacement(wait.replay, snapshot).empty?)
        wait.action = :refresh
        return true
      end
      false
    end

    def handle_recovery_wait(wait, _layout)
      recovery_started_at = monotonic_time
      payload = synchronized_network_task(_("Updating game"), ui: refresh_input_ui, admit_move: true) do
        recover_game_update(wait.revision)
      end
      room_status, snapshot, activity_entries, remote_action, remote_session_id = payload || [:failed, nil, [], nil, nil]
      Log.debug(
        "ELTEN Game Room connection recovery " \
        "table=#{table_id} session=#{@repository.session_id(@session)} " \
        "elapsed_ms=#{((monotonic_time - recovery_started_at) * 1_000).round(1)} " \
        "room_status=#{room_status} remote_action=#{remote_action || 'none'}"
      )
      if room_status == :closed
        wait.action = :room_closed
        return true
      end
      apply_room_snapshot(wait.replay, snapshot, activity_entries) if room_status == :updated
      if remote_action == :new_session
        @new_session_id = remote_session_id
        wait.action = :new_session
        return true
      elsif remote_action == :refresh || (room_status == :updated && !departed_players_for_replacement(wait.replay, snapshot).empty?)
        wait.action = :refresh
        return true
      end
      false
    end

  end

  include Input
end
