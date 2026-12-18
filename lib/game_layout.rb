require_relative "game_layout_spec"
require_relative "context_help"
require_relative "table_activity_repository"

require_relative "game_room_localization"
require_relative "table_voice_membership"
require_relative "game_room_key_modifiers"

module GameRoomLayout
  using GameRoomLocalization::Translations
  def self.voice_button_label(table, viewer: Session.name, conference: (Conference if defined?(Conference)))
    voice = table['voice']
    return _("Create voice conversation") unless voice && voice['status'] == 'ready'

    disconnect = GameRoomParticipants.same?(voice['creator'], viewer) || GameRoomTableVoice.connected?(voice,conference)
    disconnect ? _("Disconnect voice conversation") : _("Join voice conversation")
  end

  # Native Conference updates its local state asynchronously. Resolve the label
  # when this control is read/focused, without a table refresh or network poll.
  module VoiceButton
    attr_writer :voice_membership
    def voice_membership
      @voice_membership ||= GameRoomTableVoiceMembership.new(conference:(Conference if defined?(Conference)))
    end
    def voice_table=(table)
      voice_membership.observe(@voice_table) if @voice_table
      @voice_table=table
    end
    def voice_table
      voice_membership.context(@voice_table) if @voice_table
    end
    def label
      GameRoomLayout.voice_button_label(voice_table || {})
    end
    def focus(*arguments)
      @label=label
      super
    end
    def update
      @label=label
      super
    end
  end

  module ShortcutFormBehavior
    attr_accessor :game_shortcut_fields
    attr_writer :game_room_chat

    def game_shortcut_keys=(keys)
      @game_shortcut_keys = keys.to_a.map do |key|
        key.to_s.sub(/\Akey_/, "").downcase
      end.uniq
    end

    def game_shortcut_signatures=(signatures)
      @game_shortcut_signatures = signatures.to_a.map do |key, modifiers|
        [key.to_s.sub(/\Akey_/, "").downcase, modifiers.to_a.map(&:to_sym).uniq.sort]
      end
      self.game_shortcut_keys = @game_shortcut_signatures.map(&:first)
      # The host dispatches EditBox menu shortcuts before form handlers.
      # Only the duration keys override translation in chat, never clipboard
      # actions or read-only history. Rebinding also clears stale overrides.
      if @game_room_chat.respond_to?(:game_shortcut_signatures=)
        @game_room_chat.game_shortcut_signatures = @game_shortcut_signatures.select { |key, _| key == 't' }
      end
    end

    def history_navigation_signatures=(signatures)
      @history_navigation_signatures = signatures.to_a.map do |key, modifiers|
        [key.to_s.sub(/\Akey_/, "").downcase, modifiers.to_a.map(&:to_sym).uniq.sort]
      end
    end

    def key_processed(key)
      normalized = key.to_s.sub(/\Akey_/, "").downcase
      relevant = @game_shortcut_keys.to_a.include?(normalized) ||
        @history_navigation_signatures.to_a.any? { |name, _modifiers| name == normalized }
      modifiers = relevant ? GameRoomUI.modifiers_when_pressed(self, key) : []
      if @history_navigation_signatures.to_a.include?([normalized, modifiers])
        return true if editable_text_field? && !%w[comma period , . < >].include?(normalized)

        return false
      end
      # A read-only text control still owns native selection/copy commands.
      # Only text that is explicitly part of the game may opt into game keys.
      field = fields[index.to_i]
      if game_shortcut_fields && field.is_a?(EditBox) &&
          (field.flags.to_i & EditBox::Flags::ReadOnly) != 0 &&
          !game_shortcut_fields.include?(field)
        return super
      end
      if @game_shortcut_keys.to_a.include?(normalized)
        if editable_text_field?
          field = fields[index.to_i]
          return false if field.respond_to?(:game_shortcut_in_text?) && field.game_shortcut_in_text?(normalized, modifiers)
          return true if !modifiers.include?(:control) && !modifiers.include?(:alt)
          return false if @game_shortcut_signatures.to_a.include?([normalized, modifiers])

          return true
        end
        return false
      end

      super
    end

    private

    # The host names only the top-row digits. Report a keypad digit under the
    # same name when the game uses it, so every digit shortcut works on both.
    def keyevents
      events = super
      GameRoomUI::KEYPAD_CODES.each do |digit, code|
        next unless @game_shortcut_keys.to_a.include?(digit) && key_pressed?(code)
        event = [:"key_#{digit}", digit.to_sym]
        events << event unless events.include?(event)
      end
      events
    end

    def editable_text_field?
      field = fields[index.to_i] if respond_to?(:fields) && respond_to?(:index)
      return false if !defined?(EditBox) || !field.is_a?(EditBox)

      flags = field.respond_to?(:flags) ? field.flags.to_i : field.instance_variable_get(:@flags).to_i
      (flags & EditBox::Flags::ReadOnly) == 0
    end

  end

  # These controls survive game updates. Native registrations scope screen
  # commands separately from the control's own handlers and realtime timers.
  module Bindings
    def reset_bindings!
      @screen_bindings&.clear
      @screen_timers.to_a.each { |timer| delete_timer(timer) }
      @screen_timers = []
    end

    def on(event, *arguments, &handler)
      screen_bindings.on(self, event, *arguments, &handler)
    end

    def bind_context(header = "", &handler)
      screen_bindings.context(self, header, &handler)
    end

    def add_timer(timer, *arguments)
      (@screen_timers ||= []) << timer
      super
    end

    # Realtime clients own and remove their timer; rebinding game commands
    # must not detach a still displayed field between HTTP operations.
    def retain_binding_timer(timer)
      @screen_timers&.delete(timer)
    end

    def add_tip(tip)
      @screen_tips ||= []
      return if @screen_tips.include?(tip)

      @screen_tips << tip
      super
    end

    private

    def screen_bindings
      @screen_bindings ||= EltenAPI::Controls::FormBindings.new
    end
  end

  class Screen
    attr_accessor :activity_cursor, :session_id, :game_client
    attr_reader :binding_generation
    attr_reader :surface, :history, :users, :chat, :back_button, :form,
      :primary_button, :restart_button, :waiting_status, :phase, :voice_button, :channel_space

    def computer_changes
      @computer_changes ||= GameRoomUI::ComputerChangeBuffer.new
    end

    def initialize(
      view_spec:, surface_state: {}, history_items: [], user_items: [],
      history_index: nil, users_index: 0,
      focus_location: nil, previous_surface_identity: nil,
      users_header: "", chat_text: "", chat_index: 0, chat_check: 0,
      chat_control: nil, phase: :active, own_table: false, final_status: nil
    )
      @surface_identity = previous_surface_identity
      @user_items = []
      require_relative 'game_history_view'
      @history = GameRoomHistory::View.new
      @users = GameSurfaces::RefreshAwareListBox.new([], header: "", quiet: true)
      @chat = chat_control || GameSurfaces::RefreshAwareEditBox.new(
        _("Chat"), text: chat_text.to_s, quiet: true, max_length: TableActivityRepository::MESSAGE_MAX_LENGTH
      )
      @chat.restore_selection(index: chat_index, check: chat_check) if chat_control == nil
      @primary_button = Button.new(_("Start game"))
      @voice_button = Button.new(GameRoomLayout.voice_button_label({})).extend(VoiceButton)
      @restart_button = Button.new(_("Restart game"))
      @waiting_status = GameSurfaces::RefreshAwareListBox.new([], header: "", quiet: true)
      @status_command_buttons = {}
      @back_button = Button.new(_("Leave"))
      @form = GameSurfaces::RefreshAwareForm.new([], index: 0, quiet: true)
      @form.game_room_entry_boundary = true
      @form.game_room_table_controls = true
      @form.game_room_conference_refresh = -> { refresh_conference_controls }
      @preserved_hand_surface_state = nil
      @form.extend(ShortcutFormBehavior)
      @form.game_room_chat = @chat
      binding_controls.each { |control| control.extend(Bindings) }
      update(
        view_spec: view_spec, surface_state: surface_state,
        history_items: history_items, user_items: user_items, users_header: users_header,
        phase: phase, own_table: own_table, final_status: final_status, focus_location: focus_location,
        history_index: history_index, users_index: users_index
      )
    end

    def begin_bindings
      @binding_generation = @binding_generation.to_i + 1
      binding_controls.each(&:reset_bindings!)
      GameRoomContextHelp.replace(@form.fields, [], source: :game)
      @form.game_shortcut_signatures = []
      @form.game_shortcut_fields = []
      @history.game_shortcut_signatures = []
      @form.history_navigation_signatures = []
      @form.game_room_general_help_tips = []
      @form.game_room_text_help_tips = []
    end

    def bind_status_commands(&callback)
      @status_command_buttons.each { |id, button| button.on(:press) { callback.call(id) } }
    end

    def selected_participant
      index = @users.index
      return nil unless index.is_a?(Integer) && index >= 0 && index < @user_items.length
      item = @user_items[index]
      item.respond_to?(:participant) ? item.participant : item&.to_s
    end

    def update_users(items, header: @users.header)
      @user_items = items.to_a
      labels = @user_items.map(&:to_s)
      keys = @user_items.map do |item|
        id = item.respond_to?(:participant) ? item.participant : item.to_s
        id.to_s.downcase
      end
      if @users.options != labels || @user_keys != keys
        @users.update_options(labels, keys: keys)
        @user_keys = keys
      end
      @users.header = header
    end

    def update_history(items, header: @history.header, follow_tail: @history.following_tail?)
      @history.replace_entries(items, follow_tail: follow_tail)
      @history.header = GameRoomContent.utf8(header)
    end

    def update(view_spec:, history_items:, user_items:, users_header:,
      phase: :active, own_table: false, final_status: nil, surface_state: nil, focus_location: nil,
      history_index: nil, users_index: nil, reset_surface: false, new_game: false)
      raise ArgumentError, "a game screen requires a view specification" if !view_spec.is_a?(ViewSpec)
      previous_decision_key = @view_spec&.decision_focus_key
      @decision_focus_changed = false

      # Chat, history and people belong to the room, not the match. A remote
      # start/end must not take focus from them or interrupt a text selection.
      # Only game/status fields move to the new phase's meaningful control.
      phase_transition = @phase == nil || @phase != phase || new_game
      previous_location = focus_location || self.focus_location
      location = transition_focus_location(previous_location, phase, phase_transition)
      old_identity = @surface_identity
      old_field = @form.fields[@form.index.to_i]
      hand_update = GameSurfaces.hand_surface?(view_spec.surface)
      previous_hand = GameSurfaces.hand_surface?(@view_spec&.surface)
      if new_game || reset_surface
        @preserved_hand_surface_state = nil
      elsif previous_hand && !hand_update && @surface != nil
        # A staged action may temporarily replace the hand with another
        # control, such as UNO's colour selector. Keep the hand cursor until
        # the hand returns instead of replacing it with the transient list's
        # position.
        @preserved_hand_surface_state = @surface.state
      end
      state = surface_state || (previous_hand && !hand_update && @preserved_hand_surface_state) || @surface&.state || {}
      if hand_update && !previous_hand && @preserved_hand_surface_state != nil
        state = @preserved_hand_surface_state
      end
      if reset_surface || @view_spec == nil || @view_spec.surface != view_spec.surface
        previous = new_game || reset_surface ? nil : @surface
        @surface = if view_spec.surface == nil
          nil
        elsif hand_update || reconciled_surface?(view_spec.surface)
          GameSurfaces.reconcile(view_spec.surface, previous: previous, state: state)
        else
          GameSurfaces.build(view_spec.surface, state: state)
        end
      end
      @preserved_hand_surface_state = nil if hand_update
      @view_spec = view_spec
      @surface_identity = surface_identity_for(view_spec.surface)
      location = [:game, 0] if location[0] == :game && old_identity != @surface_identity
      if hand_update && !phase_transition && location[0] == :game && @surface != nil && @surface.fields.include?(old_field)
        location = [:game, @surface.fields.index(old_field)]
      end
      update_users(user_items, header: users_header)
      follow_history_tail = !(phase_transition && location.first == :history) && @history.following_tail?
      update_history(history_items, header: text_or_default(view_spec.history_header, _("Game history")), follow_tail: follow_history_tail)
      @history.empty_label = text_or_default(view_spec.history_empty_label, _("No moves yet")) if @history.respond_to?(:empty_label=)
      @history.entry_index = bounded_index(history_index, @history.items) if history_index != nil
      @users.index = bounded_index(users_index, @user_items) if users_index != nil
      @phase = phase
      @restart_button.label = text_or_default(view_spec.restart_label, _("Restart game"))
      waiting_text = phase == :finished ? _("Waiting for a new game to start") : _("Waiting for the game to start")
      waiting_text = view_spec.finished_text if phase == :finished && view_spec.finished_text != nil
      waiting_text = final_status if phase == :finished && final_status
      @waiting_status.options = [waiting_text] if @waiting_status.options != [waiting_text]
      @waiting_status.index = 0
      reconcile_status_command_buttons(view_spec.status_commands)
      status_fields = phase_status_fields(view_spec, phase, own_table && !final_status)
      game_fields = @surface == nil ? [] : @surface.fields
      location = decision_focus_location(view_spec, location, game_fields, phase, new_game, previous_decision_key)
      trailing_fields = @surface.respond_to?(:fields_for_parts) ? @surface.fields_for_parts(view_spec.trailing_parts) : []
      section_fields = {
        status: status_fields,
        game: game_fields - trailing_fields,
        game_actions: trailing_fields,
        users: [@users,@voice_button,*Array(@channel_space)],
        chat: [@chat], history: [@history]
      }
      @content_fields = []
      @field_locations = []
      view_spec.sections.each do |section|
        section_fields.fetch(section).each_with_index do |field, index|
          @content_fields << field
          @field_locations << ([:game, :game_actions].include?(section) ? [:game, game_fields.index(field)] : [section, index])
        end
      end
      new_fields = @content_fields + [@back_button]
      replace_form_fields(new_fields, location, surface_changed: old_identity != @surface_identity)
      @form.cancel_button = @back_button
      @surface.attach_form(@form) if @surface.respond_to?(:attach_form)
      refresh_conference_controls
      self
    end

    # Conference membership changes locally, without a table/game event. Keep
    # the same control and focused object; only its visibility changes.
    def refresh_conference_controls
      return unless @content_fields&.include?(@voice_button)
      connected = GameRoomConferenceControls.connected?
      focused = @form.fields[@form.index.to_i]
      if connected && @channel_space == nil
        @channel_space = GameRoomConferenceControls.build_space
        index = @content_fields.index(@voice_button) + 1
        @content_fields.insert(index, @channel_space)
        @field_locations.insert(index, [:users, 2])
        @form.fields.insert(@form.fields.index(@voice_button) + 1, @channel_space)
        # Native hidden flags use field indices. Inserting a control shifts
        # Leave too; reset the same table-owned flags as the normal update.
        @form.show_all
        @form.hide(@back_button)
        @form.index = @form.fields.index(focused) if focused
      end
      return if @channel_space == nil
      if connected
        @form.show(@channel_space)
      else
        @form.hide(@channel_space)
        @form.index = @form.fields.index(@voice_button) if focused.equal?(@channel_space)
      end
    end

    private def phase_status_fields(view_spec, phase, own_table)
      status_actions = view_spec.status_commands.filter_map do |command|
        @status_command_buttons[command.id.to_s]
      end
      if phase == :waiting
        (own_table ? [@primary_button] : [@waiting_status]) + status_actions
      elsif phase == :finished
        (own_table && view_spec.restartable ? [@restart_button] : [@waiting_status]) + status_actions
      else
        []
      end
    end

    private def decision_focus_location(view_spec, location, game_fields, phase, new_game, previous_decision_key)
      # A new decision may select its actionable control, once per boundary.
      # Never interrupt room text, or refocus for another participant's reply.
      if phase == :active && location[0] == :game && view_spec.decision_focus_key != nil &&
          (new_game || previous_decision_key != view_spec.decision_focus_key)
        target = if @surface.respond_to?(:fields_for_parts)
          @surface.fields_for_parts([view_spec.decision_focus_part.to_s]).first
        elsif view_spec.decision_focus_part.nil?
          game_fields.first
        end
        if target && game_fields.include?(target)
          index = view_spec.decision_focus_index
          if index.is_a?(Integer) && index >= 0 && target.respond_to?(:index=) &&
              target.respond_to?(:options) && index < target.options.length
            target.index = index
          end
          location = [:game, game_fields.index(target)]
          @decision_focus_changed = true
        end
      end
      location
    end

    private def transition_focus_location(previous_location, phase, phase_transition)
      keep_room_focus = [:chat, :history, :users].include?(previous_location.to_a.first)
      if phase_transition && !keep_room_focus
        phase == :active ? [:game, 0] : [:status, 0]
      else
        previous_location || [:status, 0]
      end
    end

    def focus_location
      @field_locations&.[](@form.index.to_i)
    end

    def decision_focus_changed?; @decision_focus_changed == true; end

    def focus_users
      @form.index = form_index_for_location([:users, 0])
    end

    def focus_game(field_index: 0, silent: false)
      index = form_index_for_location([:game, field_index.to_i])
      return if @form.index.to_i == index
      field = @form.fields[index]
      field.suppress_next_focus! if silent && field.respond_to?(:suppress_next_focus!)
      @form.index = index
    ensure
      field.clear_suppressed_focus! if silent && field.respond_to?(:clear_suppressed_focus!)
    end

    def shortcut_fields
      @content_fields.reject { |field| field.equal?(@chat) || field.equal?(@history) }
    end

    # Only visible game controls, never the participant list, history or chat.
    def game_help_fields
      @content_fields.each_with_index.filter_map do |field, index|
        field if @field_locations[index].to_a.first == :game
      end
    end

    def suppress_focus!
      field = @form.fields[@form.index.to_i]
      field.suppress_next_focus! if field.respond_to?(:suppress_next_focus!)
    end

    def wait_without_announcement
      @form.wait_without_announcement
    end

    def snapshot
      location = focus_location
      follows_tail = @history.following_tail?
      Snapshot.new(
        surface_state: @surface&.state || {},
        history_index: follows_tail ? [@history.items.length - 1, 0].max : @history.entry_index,
        users_index: @users.index.to_i, form_index: @form.index.to_i,
        focus_location: location, surface_identity: @surface_identity,
        history_follows_tail: follows_tail, chat_text: @chat.text,
        chat_index: @chat.index.to_i, chat_check: @chat.check.to_i
      )
    end

    def take_cursor_announcement
      location = focus_location.to_a
      field_index = @phase == :active && location[0] == :game ? location[1] : nil
      @surface&.take_cursor_announcement(field_index)
    end

    private

    def binding_controls
      [@form, @users, @history, @primary_button, @restart_button, @waiting_status, @voice_button,
        *@status_command_buttons.values, @back_button]
    end

    def reconcile_status_command_buttons(commands)
      current = @status_command_buttons
      @status_command_buttons = commands.to_a.each_with_object({}) do |command, buttons|
        id = command.id.to_s
        button = current[id] || Button.new(command.label.to_s)
        button.extend(Bindings) unless button.is_a?(Bindings)
        button.label = command.label.to_s
        buttons[id] = button
      end
    end

    def replace_form_fields(fields, location, surface_changed:)
      current = @form.fields[@form.index.to_i]
      new_index = form_index_for_location(location)
      replacement = fields[new_index]
      changed_control = current && !current.equal?(replacement) &&
        (surface_changed || current.class != replacement.class)
      # Only Deathmatch needs an extra handover of its real-time input.
      # Other games announce the first control from their presentation queue.
      active = changed_control && defined?(GameSurfaces::DeathmatchField) &&
        (current.is_a?(GameSurfaces::DeathmatchField) || replacement.is_a?(GameSurfaces::DeathmatchField)) &&
        defined?($activecontrols) && $activecontrols.to_a.include?(@form)
      if @form.fields != fields
        current.blur if changed_control && active && current.respond_to?(:blur)
        current.trigger(:blur) if changed_control && active
        @form.show_all
        @form.fields.replace(fields)
        @form.hide(@back_button)
      end
      @form.index = new_index if @form.index.to_i != new_index
      @form.focus if changed_control && active && @form.respond_to?(:focus)
    end

    def bounded_index(index, items)
      return 0 if items.empty?

      [[index.to_i, 0].max, items.length - 1].min
    end

    def form_index_for_location(location)
      exact = @field_locations.index(location)
      return exact if exact != nil

      matches = @field_locations.each_index.select { |index| @field_locations[index][0] == location.to_a[0] }
      if matches.empty?
        return @field_locations.index([:status, 0]) ||
          @field_locations.index([:game, 0]) ||
          @field_locations.index([:users, 0]) || 0
      end

      matches[[[location.to_a[1].to_i, 0].max, matches.length - 1].min]
    end

    def reconciled_surface?(spec)
      return true if spec.is_a?(GameSurfaces::QuestionSpec) && spec.select_default

      [GameSurfaces::WordBoardSpec, GameSurfaces::TabooSpec, GameSurfaces::DuckChallengeSpec,
        GameSurfaces::TypingSpec, GameSurfaces::DeathmatchSpec].any? { |kind| spec.is_a?(kind) }
    end

    def surface_identity_for(spec)
      if spec.is_a?(GameSurfaces::CompositeSpec)
        children = spec.parts.to_a.map { |part| "#{part.id}=#{surface_identity_for(part.surface)}" }
        return "#{spec.class.name}[#{children.join('|')}]"
      end
      id = spec.respond_to?(:id) ? spec.id.to_s : ""
      "#{spec.class.name}:#{id}"
    end

    def text_or_default(value, default)
      value.to_s.empty? ? default : value.to_s
    end
  end
end
