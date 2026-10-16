require_relative 'preferences'
require_relative '../game_room_ui'
require_relative '../participant_menu'
require_relative '../realtime/timer'

module GameRoomDeathmatch
  class KeyCapture < Button
    using GameRoomLocalization::Translations
    attr_reader :code

    def initialize
      super(GameRoomContent.utf8(_('Press a key. Enter confirms; Escape cancels.')))
    end

    def capture_pressed
      keys = (1..255).select { |code| key_pressed?(code) }
      keys -= [0x10] if keys.intersect?([0xA0, 0xA1])
      keys -= [0x11] if keys.intersect?([0xA2, 0xA3])
      keys -= [0x12] if keys.intersect?([0xA4, 0xA5])
      key = (keys - [0x0D, 0x1B]).first
      if key && @code.nil?
        modifiers = [:control, :shift, :option, :command].select do |modifier|
          keyboard_modifier_held_when_pressed?(key, modifier)
        end
        own = {0x10 => :shift, 0xA0 => :shift, 0xA1 => :shift, 0x11 => :control, 0xA2 => :control, 0xA3 => :control,
          0x12 => :option, 0xA4 => :option, 0xA5 => :option, 0x5B => :command, 0x5C => :command}
        modifiers -= [own[key]] if own.key?(key)
        modifiers.empty? ? capture(key) : refuse_chord(key, modifiers)
      end
      key
    end

    def capture(code)
      return unless @code.nil?
      @code = code
      speak(Preferences.key_name(code))
    end

    def refuse_chord(key, modifiers)
      @code = false
      names = {control: 'Ctrl', shift: 'Shift', option: 'Alt', command: 'Windows'}
      chord = (modifiers.map { |modifier| names.fetch(modifier) } + [Preferences.key_name(key)]).join('+')
      function = GameRoomParticipantMenu.entries.find { |entry| entry.help_key == chord }&.label
      function = _('Deathmatch settings') if chord == 'Ctrl+P'
      function = _('Accept invitation') if chord == 'Ctrl+J'
      function ||= _('Key combinations')
      speak(GameRoomContent.utf8(_('Reserved shortcut %{key}: %{function}.')) %
        {key: chord, function: GameRoomContent.utf8(function)})
    end

    def key_processed(key); key.to_s.sub(/\Akey_/, '') != 'enter'; end
  end

  class KeyCaptureForm < GameRoomUI::Form
    def update
      EltenAPI::KeyboardState.clear_current_frame if fields.first.capture_pressed
      super
    end

    def game_room_hotkey_action(key)
      return super unless key.is_a?(Integer) && key.between?(1, 12)
      GameRoomUI::HotkeyAction.new(-> { fields.first.capture(0x6F + key) })
    end
  end

  class Settings
    using GameRoomLocalization::Translations

    def _(text); GameRoomContent.utf8(super(text)); end

    def initialize(values, hrtf:, program:, tick: nil, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) },
      additional_sections: [])
      @values, @hrtf, @program = Preferences.normalize(values), hrtf != false, program
      @tick, @clock = tick, clock
      @additional_sections = additional_sections
    end

    def wait
      categories = ListBox.new([_('General'), _('Sound'), _('Key configuration'), _('Character voices'), _('Advanced options')] +
        @additional_sections.map(&:label), header: _('Deathmatch settings'), quiet: true)
      assist = ListBox.new([_('Pause and lock signal'), _('Lock signal only'), _('Off')],
        index: @values['aim_assist'] ? (@values['aim_brake'] ? 0 : 1) : 2, header: _('Aim assist'), quiet: true)
      match_log = CheckBox.new(_('Match log (beta)'), checked: @values['match_log'])
      hrtf = CheckBox.new(_('3D sound (HRTF)'), checked: @hrtf)
      echo = CheckBox.new(_('Echolocation of my footsteps'), checked: @values['echo'])
      strength = echo_strength_field
      voice = CheckBox.new(_('Read weapon names with my own speech synthesis'), checked: @values['weapon_name_voice'] == 'speech')
      actions = ListBox.new(action_labels, header: _('Actions and keys'), quiet: true)
      restore = Button.new(_('Restore default keys'))
      save, cancel = Button.new(_('Save')), Button.new(_('Cancel'))
      character_voices = character_voice_fields
      turning = turning_fields
      reset_turning = Button.new(_('Restore default turning settings'))
      reset_turning.on(:press) do
        turning.each do |key, field|
          value = TurnSettings::DEFAULTS.fetch(key)
          key == 'turn_step' ? field.index = TurnSettings::STEPS.index(value) : field.set_text(value.to_s)
        end
        speak(_('Default turning settings restored.'))
      end
      groups = [[assist, match_log], [hrtf, echo, strength, voice], [actions, restore], character_voices.values,
        turning.values + [reset_turning]]
      groups.concat(@additional_sections.map(&:fields))
      form = GameRoomUI::Form.new([categories] + groups.drop(1).flatten + [assist, match_log, save, cancel], program: @program, quiet: true)
      form.accept_button, form.cancel_button = save, cancel
      accepted = false
      refresh = -> do
        groups.flatten.each { |field| form.hide(field) }
        groups.fetch(categories.index).each { |field| form.show(field) }
      end
      save.on(:press) do
        values, invalid = read_turning(turning)
        if invalid
          categories.index = 4
          refresh.call
          form.index = turning.fetch(invalid)
          form.focus
          speak(_('Enter a speed from 1 to 720 degrees per second, an acceleration time from 0 to 3 seconds and a hold delay from 0 to 500 milliseconds. Maximum speed cannot be lower than initial speed. Zero disables the corresponding delay or acceleration.'), stop: false)
        else
          @values.merge!(values)
          accepted = true
          form.resume
        end
      end
      cancel.on(:press) { form.resume }
      categories.on(:move) { refresh.call }
      actions.on(:select) do
        edit_keys(Preferences::ACTIONS.keys.fetch(actions.index))
        actions.options = action_labels
        form.focus
      end
      restore.on(:press) do
        if confirm_change(_('Restore all default Deathmatch keys?'))
          @values['keys'] = Preferences.default_keys
          actions.options = action_labels
        end
        form.index = actions
        form.focus
      end
      refresh.call
      wait_form(form)
      stop_preview
      return nil unless accepted
      settings_result(voice, assist, match_log, echo, strength, character_voices, hrtf)
    end

    private

    def echo_strength_field
      labels = Preferences::ECHO_STRENGTHS.map do |value|
        next _('0 dB (natural level)') if value.zero?
        (value == 6 ? _('+%{strength} dB (default)') : _('+%{strength} dB')) % {strength: value}
      end
      ListBox.new(labels, index: Preferences::ECHO_STRENGTHS.index(@values['echo_strength']),
        header: _('Echo strength'), quiet: true)
    end

    def settings_result(voice, assist, match_log, echo, strength, character_voices, hrtf)
      @values['weapon_name_voice'] = voice.checked ? 'speech' : 'samples'
      @values['aim_assist'] = assist.index != 2
      @values['aim_brake'] = assist.index == 0
      @values['match_log'] = match_log.checked == true
      @values['echo'] = echo.checked == true
      @values['echo_strength'] = Preferences::ECHO_STRENGTHS.fetch(strength.index)
      @values['character_voices'] = character_voices.to_h do |profession, field|
        [profession, CharacterVoices::BY_PROFESSION.fetch(profession).fetch(field.index)]
      end
      result = {preferences: Preferences.normalize(@values), hrtf: hrtf.checked == true}
      unless @additional_sections.empty?
        result[:additional_settings] = @additional_sections.each_with_object({}) { |section, values| values.merge!(section.values) }
      end
      result
    end

    def turning_fields
      {'turn_step' => ListBox.new(TurnSettings::STEPS.map(&:to_s), header: _('Degrees per short key press'),
          index: TurnSettings::STEPS.index(@values['turn_step']), quiet: true),
        'turn_start_speed' => EditBox.new(_('Initial turning speed (degrees per second)'), text: @values['turn_start_speed'].to_s),
        'turn_max_speed' => EditBox.new(_('Maximum turning speed (degrees per second)'), text: @values['turn_max_speed'].to_s),
        'turn_ramp' => EditBox.new(_('Time to maximum speed (seconds; 0 for immediate)'), text: @values['turn_ramp'].to_s),
        'turn_hold_delay_ms' => EditBox.new(_('Delay before continuous turning (milliseconds)'), text: @values['turn_hold_delay_ms'].to_s)}
    end

    def read_turning(fields)
      values = {'turn_step' => TurnSettings::STEPS.fetch(fields.fetch('turn_step').index)}
      fields.each do |key, field|
        next if key == 'turn_step'
        number = Float(field.text.strip.tr(',', '.'), exception: false)
        range = TurnSettings.range(key)
        return [nil, key] unless number && number.finite? && range.cover?(number)
        values[key] = number
      end
      return [nil, 'turn_max_speed'] if values['turn_max_speed'] < values['turn_start_speed']
      [values, nil]
    end

    def character_voice_fields
      labels = [_('Character voice: Soldier'), _('Character voice: Berserker'),
        _('Character voice: Partisan'), _('Character voice: Mercenary')]
      CharacterVoices::BY_PROFESSION.each_with_index.to_h do |(profession, ids), index|
        options = ids.each_index.map { |n| _('Voice %{number}') % {number: n + 1} }
        field = ListBox.new(options, header: labels[index],
          index: ids.index(@values['character_voices'][profession]), quiet: true)
        field.add_tip(_('Space: play this voice.'))
        field.on(:key_space) { preview_voice(ids[field.index]) if field.send(:key_first_pressed?, :key_space) }
        field.on(:move) { stop_preview }
        [profession, field]
      end
    end

    def preview_voice(id)
      stop_preview
      clips = CharacterVoices::DATA[id]
      return unless clips && @program.respond_to?(:play_sound_from_asset)
      @preview_index = (@preview_index || -1) + 1
      asset = @preview_index.even? ? clips[:pain][0] : clips[:death][0]
      volume = @program.respond_to?(:game_room_sound_volume, true) ? @program.send(:game_room_sound_volume, asset).to_f : 1.0
      @preview = @program.play_sound_from_asset(asset, volume: volume, sample: false, loop: false)
    end

    def stop_preview
      @preview&.close
      @preview = nil
    end

    def action_labels
      @values['keys'].map do |action, keys|
        names = keys.empty? ? _('No keys') : keys.map { |key| Preferences.key_name(key) }.join(', ')
        _('%{action}: %{keys}') % {action: Preferences.label(action), keys: names}
      end
    end

    def edit_keys(action)
      keys = ListBox.new(key_labels(action), header: Preferences.label(action), quiet: true)
      keys.add_tip(_('Delete: remove the selected key.'))
      add, close = Button.new(_('Add key')), Button.new(_('Close'))
      form = GameRoomUI::Form.new([keys, add, close], program: @program, quiet: true)
      form.cancel_button = close
      close.on(:press) { form.resume }
      keys.on(:key_delete) do
        code = @values['keys'].fetch(action)[keys.index]
        if code && confirm_change(_('Remove key %{key} from %{action}?') % {key: Preferences.key_name(code), action: Preferences.label(action)})
          @values['keys'][action].delete(code)
          keys.options = key_labels(action)
        end
        keys.index = keys.index.clamp(0, [keys.options.length - 1, 0].max)
        form.focus
      end
      add.on(:press) do
        code = capture_key
        error = assign_key(action, code) if code
        keys.options = key_labels(action)
        keys.index = @values['keys'][action].index(code) || keys.index
        form.index = keys
        form.focus
        speak(error, stop: false) if error
      end
      wait_form(form)
    end

    def key_labels(action)
      @values['keys'].fetch(action).map { |key| Preferences.key_name(key) }
    end

    def capture_key
      field = KeyCapture.new
      accept, cancel = Button.new(_('Confirm')), Button.new(_('Cancel'))
      form = KeyCaptureForm.new([field, accept, cancel], program: @program, quiet: true)
      form.accept_button, form.cancel_button = accept, cancel
      code = nil
      accept.on(:press) { code = field.code; form.resume unless code.nil? }
      field.on(:press) { accept.press }
      cancel.on(:press) { form.resume }
      wait_form(form)
      code
    end

    def assign_key(action, code)
      error = Preferences.refusal(action, code)
      return error if error
      owner = @values['keys'].find { |_, keys| keys.include?(code) }&.first
      if owner == action
        return _('Key %{key} is already assigned to this action.') % {key: Preferences.key_name(code)}
      end
      if owner
        message = _('Key %{key} is already assigned to: %{action}. Overwrite?') %
          {key: Preferences.key_name(code), action: Preferences.label(owner)}
        return unless confirm_change(message)
        @values['keys'][owner].delete(code)
      end
      @values['keys'][action] << code
      nil
    end

    def confirm_change(message)
      text = GameRoomUI::HelpText.new(message, type: EditBox::Flags::ReadOnly, text: message, quiet: true)
      yes, no = Button.new(_('Yes')), Button.new(_('No'))
      form = GameRoomUI::Form.new([text, yes, no], program: @program, quiet: true)
      form.cancel_button = no
      result = false
      yes.on(:press) { result = true; form.resume }
      no.on(:press) { form.resume }
      wait_form(form)
      result
    end

    def wait_form(form)
      timer = GameRoomRealtime::Timer.new(clock: @clock, &@tick) if @tick
      form.add_timer(timer) if timer
      form.wait
    ensure
      timer&.stop
      form.delete_timer(timer) if timer
      EltenAPI::KeyboardState.clear_current_frame if defined?(EltenAPI::KeyboardState)
    end
  end
end
