require_relative 'host_bridge'
require_relative 'game_room_key_modifiers'
require_relative "game_room_preferences"
require_relative "context_help"
require_relative "game_room_ping"
require_relative "game_room_pending_operation"
require_relative "conference_controls"

# The host handles function keys before Form events. Intercept dispatch, not
# saved QuickActions or host sources. Only a currently waiting Game Room form
# in the host's active-controls list can replace a native action. The bridge
# holds no application/runtime reference. Upgrade the legacy fixed-key bridge
# once; subsequent application reloads reuse dynamic control dispatch.
require_relative "game_room_localization"

module GameRoomUI
  using GameRoomLocalization::Translations
  HostForm = ::Form
  # Read-only text retains the native reading/selection/copy commands, but
  # Enter belongs to the dialog's Close button rather than a multiline editor.
  class HelpText < EditBox
    def key_processed(key)
      return false if key.to_s.sub(/\Akey_/, '') == 'enter'
      super
    end
  end
  VOLUME_LABELS = {
    "all" => "All Power Games sounds", "game" => "Game sounds",
    "room" => "Sounds when someone enters or leaves a room",
    "chat" => "Chat sounds", "music" => "All game background music",
    "notifications" => "Invitation and Power Games notification sounds"
  }.freeze
  GLOBAL_TIPS = [
    "F2: lower the selected Power Games sound volume.",
    "F3: raise the selected Power Games sound volume.",
    "Shift+F2: select the previous sound group.",
    "Shift+F3: select the next sound group.",
    "Ctrl+F2: enable or disable additional game sound effects.",
    "Ctrl+F4: read HTTP ping and available Communications relay or P2P ping."
  ].freeze
  HotkeyAction = Struct.new(:callback) do
    def action; :game_room_hotkey; end

    def call
      callback.call
    end
  end
  # ELTEN QuickActions adds 12 for Ctrl and negates keys with Shift.
  DIRECT_VOLUME_KEYS = {
    17 => [0x74, :main_modifier, "all", 2].freeze,
    18 => [0x75, :main_modifier, "all", 3].freeze,
    -5 => [0x74, :shift, "music", 2].freeze,
    -6 => [0x75, :shift, "music", 3].freeze
  }.freeze
  VolumeHold = Struct.new(:key, :modifier, :group, :direction, :first_level, :level)

  module DirectVolumeControl
    attr_accessor :game_room_volume_reader, :game_room_volume_writer, :game_room_mixer_toggle

    private

    def direct_game_room_volume_action(key)
      if [19, -7].include?(key) && game_room_program&.respond_to?(:toggle_game_room_audio, true)
        return HotkeyAction.new(lambda do
          @game_room_volume_hold = nil
          game_room_program.__send__(:toggle_game_room_audio, music: key == -7, staged_toggle: game_room_mixer_toggle)
        end)
      end
      binding = DIRECT_VOLUME_KEYS[key]
      return unless binding && game_room_program&.respond_to?(:adjust_game_room_volume, true)

      HotkeyAction.new(lambda do
        hold = VolumeHold.new(*binding)
        hold.first_level = hold.level = apply_game_room_volume_step(hold, announce: true)
        @game_room_volume_hold = hold
      end)
    end

    def update_game_room_volume_hold
      hold = @game_room_volume_hold
      return unless hold
      owner = $lastactivecontrols.to_a.reverse.find do |control|
        control.respond_to?(:game_room_hotkeys_active?) && control.game_room_hotkeys_active?
      end
      unless owner.equal?(self) && $windowminimized != true
        @game_room_volume_hold = nil
        return
      end

      required = hold.modifier == :main_modifier ? EltenAPI::KeyboardScheme.main_modifier : hold.modifier
      if !raw_key_held?(hold.key) || [:control, :command, :option, :shift].any? { |key| modifier_held?(key) != (key == required) }
        @game_room_volume_hold = nil
        if hold.level && hold.level != hold.first_level
          game_room_program.__send__(:announce_game_room_volume, hold.group, hold.level)
        end
      # QuickActions already handled the initial press. Keep other input in
      # this frame intact (e.g. a paddle move while changing the volume).
      elsif !raw_key_first_pressed?(hold.key) && raw_key_pressed?(hold.key, repeat: true)
        hold.level = apply_game_room_volume_step(hold, announce: false)
      end
    end

    def apply_game_room_volume_step(hold, announce:)
      game_room_program.__send__(:adjust_game_room_volume, hold.direction,
        group: hold.group, reader: game_room_volume_reader, writer: game_room_volume_writer, announce: announce)
    end
  end

  module PingControl
    attr_accessor :game_room_program

    def request_game_room_ping
      EltenAPI::KeyboardState.clear_current_frame if defined?(EltenAPI::KeyboardState)
      return unless game_room_program
      service = GameRoomPing.for(game_room_program)
      service.request(game_room_program)
    end

    def update_game_room_ping
      current = $activecontrols.to_a.reverse.find do |control|
        control.respond_to?(:game_room_hotkeys_active?) && control.game_room_hotkeys_active?
      end
      return unless current.equal?(self) && game_room_program
      service = game_room_program.instance_variable_get(:@game_room_ping)
      message = service&.poll(game_room_program)
      speak(message) if message
    end
  end

  module_function

  def direct_volume_tips
    [GameRoomContextHelp.shortcut_tip('Ctrl+F5 / Ctrl+F6', _("Lower or raise all Power Games sounds")),
      GameRoomContextHelp.shortcut_tip('Shift+F5 / Shift+F6', _("Lower or raise game background music")),
      GameRoomContextHelp.shortcut_tip('Ctrl+F7', _("Toggle Power Games sounds")),
      GameRoomContextHelp.shortcut_tip('Shift+F7', _("Toggle Power Games music"))]
  end

  # Capture the login that opened a private view. A later login using the
  # same account name is a new visit; neither checking nor closing needs I/O.
  def login_scope(program, user: Session.name)
    host = program.class
    runtime = host.app_runtime if host.respond_to?(:app_runtime)
    name, login = user.to_s.downcase.freeze, Session.token.to_s.dup.freeze
    -> { !name.empty? && name == Session.name.to_s.downcase && login == Session.token.to_s &&
      (!runtime || host.app_runtime.equal?(runtime)) }
  end

  # A finite local choice, not a game action. Callers still revalidate their
  # turn/token/authority before using the selected index. One form owns focus;
  # every consumer has the same Escape and key-cleanup behavior.
  def choose_index(prompt, labels, program: nil, index: 0, flags: 0, valid: nil)
    return nil if valid && !valid.call
    labels = labels.to_a.map { |label| GameRoomContent.utf8(label) }
    return nil if labels.empty?

    list = ListBox.new(labels, header: GameRoomContent.utf8(prompt),
      index: index.to_i.clamp(0, labels.length - 1), flags: flags, quiet: true)
    accept, cancel = Button.new(_("Select")), Button.new(_("Cancel"))
    form = Form.new([list, accept, cancel], program: program, quiet: true)
    form.close_unless(&valid) if valid
    form.accept_button, form.cancel_button = accept, cancel
    form.hide(accept)
    form.hide(cancel)
    result = nil
    accept.on(:press) { result = list.index.to_i; form.resume }
    cancel.on(:press) { form.resume }
    form.wait
    result unless valid && !valid.call
  ensure
    EltenAPI::KeyboardState.clear_current_frame if form && defined?(EltenAPI::KeyboardState)
  end

  def install_hotkeys
    return unless defined?(EltenAPI::QuickActions)

    target = EltenAPI::QuickActions.singleton_class
    return if target.instance_variable_get(:@game_room_dispatch_bridge_version).to_i >= 3

    GameRoomHostBridge.prepare(target, marker: :@game_room_dispatch_bridge,
      method_name: :hotkey_actions, source: '/lib/game_room_ui.rb')
    # A lexical block retains its app namespace even without a program local.
    # Replace legacy method bodies, and compile the host bridge outside it.
    TOPLEVEL_BINDING.eval(<<~'RUBY', __FILE__, __LINE__ + 1)
      ::EltenAPI::QuickActions.singleton_class.instance_variable_get(:@game_room_dispatch_bridge).module_eval do
        def hotkey_actions(key)
          form = $activecontrols.to_a.reverse.find do |control|
            control.respond_to?(:game_room_hotkeys_active?) && control.game_room_hotkeys_active?
          end
          if form != nil && form.respond_to?(:game_room_hotkey_action)
            action = form.game_room_hotkey_action(key)
            return [action] if action != nil
          end
          super(key)
        end
      end
    RUBY
    target.instance_variable_set(:@game_room_dispatch_bridge_version, 3)
  end

  # Opt in per open view. Run before the native focus/input and any subclass
  # timers; ordinary game forms do not need an account check on every frame.
  module VisitGuard
    def wait
      return super if @game_room_visit_valid.call
      clear_game_room_key
      nil
    end

    def update
      return super if @game_room_visit_valid.call
      clear_game_room_key
      resume_for_refresh
    end
  end

  class Form < HostForm
    include PingControl
    include DirectVolumeControl
    attr_accessor :game_room_program
    attr_accessor :game_room_general_help_tips, :game_room_text_help_tips
    attr_accessor :game_room_background_help_enabled
    attr_accessor :game_room_entry_boundary
    attr_accessor :game_room_pending_operation
    attr_accessor :game_room_tournament_shortcut_enabled, :game_room_invitation_context_field
    attr_accessor :game_room_table_controls, :game_room_conference_refresh

    def initialize(fields, program: nil, **options)
      @game_room_program = program
      super(fields, **options)
    end

    def close_unless(&valid)
      @game_room_visit_valid = valid
      extend(VisitGuard)
      self
    end

    def game_room_invitation_context?
      return false unless game_room_hotkeys_active? && @game_room_program&.respond_to?(:switch_to_invited_table, true)

      $activecontrols.to_a.reverse.find do |control|
        control.respond_to?(:game_room_hotkeys_active?) && control.game_room_hotkeys_active?
      end.equal?(self)
    end

    def hascontext
      super || game_room_invitation_context?
    end

    def context(menu, submenu = true)
      super
      return if submenu && !contextinglobal_enabled?
      if game_room_table_controls && GameRoomConferenceControls.connected? && @game_room_program&.respond_to?(:toggle_conference_microphone, true)
        menu.option(GameRoomContent.utf8(GameRoomConferenceControls.microphone_label), nil, "M") do
          @game_room_program&.__send__(:toggle_conference_microphone)
        end
      end
      return unless game_room_invitation_context?
      menu.option(GameRoomContent.utf8(_("My tournaments")),nil,"T"){open_my_tournaments} if game_room_tournament_shortcut?
      menu.option(GameRoomContent.utf8(_("Tournaments")),nil,"t"){open_tournaments} if game_room_tournament_shortcut? && @game_room_program.respond_to?(:show_tournaments,true)
      return if game_room_invitation_context_field && fields[index.to_i].equal?(game_room_invitation_context_field)

      append_game_room_invitation(menu)
    end

    def game_room_invitation_shortcut?
      true
    end

    def append_game_room_invitation(menu)
      return unless game_room_invitation_context?

      menu.option(GameRoomContent.utf8(_("Accept invitation")), nil, game_room_invitation_shortcut? ? "j" : "") do
        accept_game_room_invitation
      end
    end

    def accept_game_room_invitation
      operation = game_room_pending_operation || @game_room_help_owner&.game_room_pending_operation
      return operation.reject_action if operation
      return unless @game_room_program&.respond_to?(:switch_to_invited_table, true)

      clear_game_room_key
      begin
        @game_room_program.send(:switch_to_invited_table)
      ensure
        clear_game_room_key
      end
    end

    def game_room_tournament_shortcut?
      game_room_tournament_shortcut_enabled == true && @game_room_program&.respond_to?(:show_my_tournaments, true)
    end

    def open_my_tournaments
      return unless game_room_tournament_shortcut?
      operation=game_room_pending_operation || @game_room_help_owner&.game_room_pending_operation
      return operation.reject_action if operation
      clear_game_room_key
      @game_room_program.__send__(:show_my_tournaments)
    ensure
      clear_game_room_key
    end

    def open_tournaments
      return unless game_room_tournament_shortcut? && @game_room_program.respond_to?(:show_tournaments,true)
      operation=game_room_pending_operation || @game_room_help_owner&.game_room_pending_operation
      return operation.reject_action if operation
      clear_game_room_key
      @game_room_program.__send__(:show_tournaments)
    ensure
      clear_game_room_key
    end

    def wait
      GameRoomUI.install_hotkeys
      music = @game_room_program.background_music if @game_room_program&.respond_to?(:background_music)
      music&.enter
      @game_room_waiting = true
      super
    ensure
      @game_room_waiting = false
      @game_room_volume_hold = nil
      music&.leave
    end

    def update
      update_game_room_volume_hold
      @game_room_program.send(:announce_volume_save_error) if @game_room_program&.respond_to?(:announce_volume_save_error, true)
      game_room_conference_refresh&.call
      if game_room_table_controls && game_room_hotkeys_active? && @game_room_program&.respond_to?(:toggle_conference_microphone,true) &&
          keyboard_binding_pressed?([0x4D,:control,:shift],first:true)
        clear_game_room_key
        @game_room_program.send(:toggle_conference_microphone)
      end
      if game_room_tournament_shortcut? && game_room_hotkeys_active? && !game_room_background_help? &&
          keyboard_binding_pressed?([0x54,:control,:shift],first:true)
        open_my_tournaments
      elsif game_room_tournament_shortcut? && game_room_hotkeys_active? && !game_room_background_help? &&
          keyboard_binding_pressed?([0x54,:control],first:true)
        open_tournaments
      end
      if game_room_hotkeys_active? && game_room_invitation_shortcut? && @game_room_program&.respond_to?(:switch_to_invited_table, true) &&
          main_shortcut_pressed?('j', first: true)
        # Handle this before the focused field, including chat and modal forms.
        # The existing invitation path owns admission, confirmation and cleanup.
        accept_game_room_invitation
      end
      if game_room_entry_boundary && game_room_hotkeys_active? && !game_room_background_help? && !game_room_pending_operation
        @game_room_program.dispatch_game_room_entry if @game_room_program&.respond_to?(:dispatch_game_room_entry)
      end
      maintain_game_room_scene
      if game_room_background_help?
        # Keep the native game wait alive, but send keyboard input only to the
        # help form. Maintenance may resume that wait; the help/caret survives
        # the normal replay and rebind on the next pass through GameScreen.
        game_room_background_help_form.update
        @game_room_background_timers.to_a.dup.each do |timer|
          timer.update if @game_room_background_timers.include?(timer)
        end
      else
        super
      end
      update_game_room_ping
    end

    def add_timer(timer, *arguments)
      (@game_room_background_timers ||= []) << timer if timer.is_a?(FormTimer)
      super
    end

    def delete_timer(timer)
      @game_room_background_timers&.delete(timer)
      super
    end

    def focus(*arguments)
      # A replay must not refocus either the game field or the help document.
      super unless game_room_background_help?
    end

    def resume
      if @game_room_help_owner
        @game_room_help_owner.close_game_room_background_help(self)
      else
        super
      end
    end

    def game_room_background_help?
      !@game_room_help_stack.to_a.empty?
    end

    def game_room_background_help_form
      @game_room_help_stack.to_a.last&.first
    end

    def open_game_room_background_help(dialog, on_close: nil, focus: true)
      owner = @game_room_help_owner || self
      return owner.open_game_room_background_help(dialog, on_close: on_close, focus: focus) unless owner.equal?(self)

      clear_game_room_key
      (@game_room_help_stack ||= []) << [dialog, on_close]
      dialog.instance_variable_set(:@game_room_help_owner, self)
      dialog.focus if focus
      dialog
    end

    def close_game_room_background_help(dialog, restore_focus: true)
      return unless game_room_background_help_form.equal?(dialog)

      closed, cleanup = @game_room_help_stack.pop
      closed.instance_variable_set(:@game_room_help_owner, nil)
      cleanup&.call
      clear_game_room_key
      if restore_focus
        target = game_room_background_help_form || self
        target.focus
      end
    end

    def clear_game_room_background_help
      while (dialog = game_room_background_help_form)
        close_game_room_background_help(dialog, restore_focus: false)
      end
    end

    def game_room_hotkeys_active?
      @game_room_waiting == true || @game_room_help_owner != nil || game_room_pending_operation&.active? == true
    end

    def game_room_hotkey_action(key)
      return HotkeyAction.new(-> { show_game_room_help }) if key == 1
      if key == 14 && @game_room_program&.respond_to?(:toggle_optional_game_sounds, true)
        return HotkeyAction.new(lambda do
          clear_game_room_key
          @game_room_program.send(:toggle_optional_game_sounds)
        end)
      end
      if key == 16 && @game_room_program
        return HotkeyAction.new(-> { request_game_room_ping })
      end
      direct = direct_game_room_volume_action(key)
      return direct if direct

      return nil unless [2, 3, -2, -3].include?(key) &&
        @game_room_program&.respond_to?(:adjust_game_room_volume, true)

      HotkeyAction.new(lambda do
        clear_game_room_key
        @game_room_program.send(
          :adjust_game_room_volume, key,
          reader: game_room_volume_reader, writer: game_room_volume_writer
        )
      end)
    end

    def show_game_room_help
      opened_here = false
      return if @game_room_help_open

      field = fields[index.to_i]
      tips = GameRoomContextHelp.field_tips(field)
      form_tips = respond_to?(:get_tips) ? get_tips.to_a : []
      history_tips = if field.is_a?(EditBox) && (field.flags.to_i & EditBox::Flags::ReadOnly) == 0
        game_room_text_help_tips.to_a
      else
        game_room_general_help_tips.to_a
      end
      global_tips = GLOBAL_TIPS.map { |tip| _(tip) } + GameRoomUI.direct_volume_tips
      if game_room_invitation_shortcut? && @game_room_program&.respond_to?(:switch_to_invited_table, true)
        global_tips.unshift(GameRoomContextHelp.shortcut_tip('Ctrl+J', _("Accept invitation")))
      end
      global_tips.unshift(GameRoomContextHelp.shortcut_tip('Ctrl+Shift+T',_("My tournaments"))) if game_room_tournament_shortcut?
      global_tips.unshift(GameRoomContextHelp.shortcut_tip('Ctrl+T',_("Tournaments"))) if game_room_tournament_shortcut?
      global_tips.unshift(GameRoomContextHelp.shortcut_tip('Ctrl+Shift+M',_("Mute or unmute the conference microphone"))) if game_room_table_controls && @game_room_program&.respond_to?(:toggle_conference_microphone,true)
      items = GameRoomContextHelp.clean_tips(tips + form_tips + history_tips + global_tips)
      items = [_("No shortcuts are available on this screen.")] if items.empty?
      @game_room_help_open = true
      opened_here = true
      clear_game_room_key
      list = HelpText.new(GameRoomContent.utf8(_("Keyboard shortcuts")),
        type: EditBox::Flags::ReadOnly | EditBox::Flags::MultiLine,
        text: items.map { |item| GameRoomContent.utf8(item) }.join("\n"), quiet: true)
      close = Button.new(_("Close"))
      dialog = build_game_room_help_form([list, close])
      dialog.instance_variable_set(:@game_room_help_open, true)
      dialog.game_room_volume_reader = game_room_volume_reader
      dialog.game_room_volume_writer = game_room_volume_writer
      dialog.game_room_mixer_toggle = game_room_mixer_toggle
      dialog.accept_button = close
      dialog.cancel_button = close
      dialog.hide(close)
      close.on(:press) { dialog.resume }
      owner = @game_room_help_owner || (game_room_background_help_enabled ? self : nil)
      if owner
        owner.open_game_room_background_help(dialog, on_close: -> { @game_room_help_open = false })
        opened_here = false
        return
      end
      dialog.wait
      clear_game_room_key
      # A modal help view does not replace controls or modify the parent wait.
      restore_game_room_help_focus(field)
    ensure
      @game_room_help_open = false if opened_here
    end

    private

    # Lokalny ekran może przekazać lease, bez zmiany zwykłej pomocy.
    def build_game_room_help_form(fields)
      GameRoomUI::Form.new(fields, program: @game_room_program, quiet: true)
    end

    # Końcowy powrót wyłącznie z pomocy modalnej. Domyślnie zachowuje
    # dotychczasowy field.focus; lokalny guard może przejąć go w swoim ensure.
    def restore_game_room_help_focus(field)
      field.focus if field.respond_to?(:focus)
    end

    def maintain_game_room_scene
      # ELTEN 3.0.4 dispatches main and parallel scene endpoints in loop_update.
      # The form only maintains application-owned discovery/retention work.
      return unless (@game_room_waiting || game_room_pending_operation&.active?) && !@game_room_help_owner
      return unless $mainthread && $currentthread.equal?(Thread.current)
      @game_room_program.cleanup_game_room_launches if @game_room_program&.respond_to?(:cleanup_game_room_launches)
      @game_room_program.maintain_game_room_scene if @game_room_program&.respond_to?(:maintain_game_room_scene)
    end

    def clear_game_room_key
      EltenAPI::KeyboardState.clear_current_frame if defined?(EltenAPI::KeyboardState)
    end
  end

  # Reports finish on the normal UI tick, never on a worker or in a modal
  # wait. Closing the owning screen clears its callback.
  class StatisticsForm < Form
    attr_writer :statistics_update

    def update
      super
      @statistics_update&.call
    end
  end

  # NotificationPresentation only supports a sound path, not a volume. Its
  # sound getter is read by the host at delivery, AFTER suppression/DND checks.
  # Use the app's SoundPool then and return nil to prevent a second host sound.
  module NotificationSound
    attr_accessor :game_room_notice_player

    def sound
      if !@game_room_notice_played
        @game_room_notice_played = true
        game_room_notice_player&.call
      end
      nil
    end
  end
end
