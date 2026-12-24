require_relative 'weapons'
require_relative 'character_voices'
require_relative 'turn_settings'
require_relative '../game_content'
require_relative '../game_room_localization'

module GameRoomDeathmatch
  module Preferences
    using GameRoomLocalization::Translations
    def self.N_(text); text; end
    ACTIONS = {
      'forward' => [N_('Move forward'), [0x57, 0x26]],
      'backward' => [N_('Move backward'), [0x53, 0x28]],
      'left' => [N_('Step left'), [0x41]],
      'right' => [N_('Step right'), [0x44]],
      'turn_left' => [N_('Turn left'), [0x4A, 0x25]],
      'turn_right' => [N_('Turn right'), [0x4C, 0x27]],
      'snap_left' => [N_('Turn left by 45 degrees'), [0x55]],
      'snap_right' => [N_('Turn right by 45 degrees'), [0x4F]],
      'quarter_left' => [N_('Turn to the previous cardinal direction (anticlockwise)'), [0x51]],
      'quarter_right' => [N_('Turn to the next cardinal direction (clockwise)'), [0x45]],
      'turn_around' => [N_('Turn around by 180 degrees'), [0xBC]],
      'attack' => [N_('Attack'), [0x4B, 0xA2, 0xA3]],
      'jump' => [N_('Jump'), [0x20]],
      'reload' => [N_('Reload'), [0x52, 0xA0, 0xA1]],
      'weapon_previous' => [N_('Previous weapon'), [0xDB]],
      'weapon_next' => [N_('Next weapon'), [0xDD]]
    }.merge(Weapons::KEY_SELECT_COMMANDS.to_h do |action, id|
      [action, [Weapons.fetch(id).name, [(0x31..0x39).to_a.concat([0x30, 0xBD, 0xBB]).fetch(id)]]]
    end).merge('ability_left' => [N_('Charge forward / dodge left'), [0x4D]],
      'ability_right' => [N_('Dodge right (Partisan)'), [0xBE]])
      .transform_values { |label, keys| [label.freeze, keys.freeze].freeze }.freeze
    KEY_NAMES = {0x20 => N_('Space'), 0x25 => N_('Left arrow'), 0x26 => N_('Up arrow'), 0x27 => N_('Right arrow'),
      0x28 => N_('Down arrow'), 0xA0 => N_('Left Shift'), 0xA1 => N_('Right Shift'), 0xA2 => N_('Left Ctrl'), 0xA3 => N_('Right Ctrl'),
      0xBA => ';', 0xBB => '=', 0xBC => ',', 0xBD => '-', 0xBE => '.', 0xBF => '/',
      0xC0 => '`', 0xDB => '[', 0xDC => '\\', 0xDD => ']', 0xDE => "'"}.freeze
    CAPTURE_KEY_NAMES = KEY_NAMES.merge(
      0x01 => N_('Left mouse button'), 0x02 => N_('Right mouse button'), 0x03 => N_('Break'),
      0x04 => N_('Middle mouse button'), 0x05 => N_('Mouse button 4'), 0x06 => N_('Mouse button 5'),
      0x08 => N_('Backspace'), 0x09 => N_('Tab'), 0x0C => N_('Clear key'), 0x0D => N_('Enter'),
      0x10 => N_('Shift'), 0x11 => N_('Ctrl'), 0x12 => N_('Alt'), 0x14 => N_('Caps Lock'),
      0x15 => N_('IME Kana / Hangul'), 0x16 => N_('IME on'), 0x17 => N_('IME Junja'),
      0x18 => N_('IME final'), 0x19 => N_('IME Hanja / Kanji'), 0x1A => N_('IME off'), 0x1B => N_('Escape'),
      0x1C => N_('IME convert'), 0x1D => N_('IME nonconvert'), 0x1E => N_('IME accept'), 0x1F => N_('IME mode change'),
      0x21 => N_('Page Up'), 0x22 => N_('Page Down'), 0x23 => N_('End'), 0x24 => N_('Home'),
      0x29 => N_('Select'), 0x2A => N_('Print'), 0x2B => N_('Execute'), 0x2C => N_('Print Screen'),
      0x2D => N_('Insert'), 0x2E => N_('Delete'), 0x2F => N_('Help'),
      0x5B => N_('Left Windows'), 0x5C => N_('Right Windows'), 0x5D => N_('Applications'), 0x5F => N_('Sleep'),
      0x6A => N_('Numpad multiply'), 0x6B => N_('Numpad add'), 0x6C => N_('Numpad separator'),
      0x6D => N_('Numpad subtract'), 0x6E => N_('Numpad decimal'), 0x6F => N_('Numpad divide'),
      0x90 => N_('Num Lock'), 0x91 => N_('Scroll Lock'), 0xA4 => N_('Left Alt'), 0xA5 => N_('Right Alt'),
      0xA6 => N_('Browser back'), 0xA7 => N_('Browser forward'), 0xA8 => N_('Browser refresh'),
      0xA9 => N_('Browser stop'), 0xAA => N_('Browser search'), 0xAB => N_('Browser favorites'), 0xAC => N_('Browser home'),
      0xAD => N_('Volume mute'), 0xAE => N_('Volume down'), 0xAF => N_('Volume up'),
      0xB0 => N_('Next track'), 0xB1 => N_('Previous track'), 0xB2 => N_('Media stop'), 0xB3 => N_('Media play / pause'),
      0xB4 => N_('Launch mail'), 0xB5 => N_('Launch media player'), 0xB6 => N_('Launch application 1'), 0xB7 => N_('Launch application 2'),
      0xC3 => N_('Gamepad A'), 0xC4 => N_('Gamepad B'), 0xC5 => N_('Gamepad X'), 0xC6 => N_('Gamepad Y'),
      0xC7 => N_('Gamepad right shoulder'), 0xC8 => N_('Gamepad left shoulder'),
      0xC9 => N_('Gamepad left trigger'), 0xCA => N_('Gamepad right trigger'),
      0xCB => N_('Gamepad D-pad up'), 0xCC => N_('Gamepad D-pad down'),
      0xCD => N_('Gamepad D-pad left'), 0xCE => N_('Gamepad D-pad right'),
      0xCF => N_('Gamepad menu'), 0xD0 => N_('Gamepad view'),
      0xD1 => N_('Gamepad left stick button'), 0xD2 => N_('Gamepad right stick button'),
      0xD3 => N_('Gamepad left stick up'), 0xD4 => N_('Gamepad left stick down'),
      0xD5 => N_('Gamepad left stick right'), 0xD6 => N_('Gamepad left stick left'),
      0xD7 => N_('Gamepad right stick up'), 0xD8 => N_('Gamepad right stick down'),
      0xD9 => N_('Gamepad right stick right'), 0xDA => N_('Gamepad right stick left'),
      0xDF => N_('OEM 8'), 0xE2 => N_('OEM 102 (ISO backslash)'), 0xE5 => N_('IME process'), 0xE7 => N_('Unicode input'),
      0xF6 => N_('Attn'), 0xF7 => N_('CrSel'), 0xF8 => N_('ExSel'), 0xF9 => N_('Erase EOF'),
      0xFA => N_('Media Play'), 0xFB => N_('Zoom'), 0xFD => N_('PA1'), 0xFE => N_('Clear key')).freeze
    RESERVED = {
      0x47 => N_('Read experience and levels'),
      0x48 => N_('Read health / team health / toggle 3D sound'), 0x58 => N_('Read ammunition and magazines / Shift+X: read weapon name'),
      0x42 => N_('Read coordinates / inventory'), 0x5A => N_('Read direction'), 0x56 => N_('Locate the nearest player'),
      0x09 => N_('Move between fields'), 0x0D => N_('Confirm'), 0x1B => N_('Cancel'),
      0x10 => N_('Shift modifier'), 0x11 => N_('Ctrl modifier'), 0x12 => N_('Menu modifier'),
      0xA4 => N_('Menu modifier'), 0xA5 => N_('Menu modifier'), 0x5B => N_('Windows shortcuts'),
      0x5C => N_('Windows shortcuts'), 0x5D => N_('Context menu'), 0x21 => N_('History navigation'),
      0x22 => N_('History navigation'), 0x23 => N_('History navigation'), 0x24 => N_('History navigation'),
      0x2D => N_('Screen reader commands'), 0x2E => N_('Delete'), 0x08 => N_('Backspace')
    }.merge((0x70..0x7B).to_h { |key| [key, N_('Function key shortcuts')] }).freeze
    ECHO_STRENGTHS = [0, 3, 6, 9, 12].freeze

    module_function

    def default_keys
      ACTIONS.to_h { |action, (_, keys)| [action, keys.dup] }
    end

    def normalize(values)
      source = values.is_a?(Hash) ? values : {}
      stored = source['keys'].is_a?(Hash) ? source['keys'] : {}
      keys = ACTIONS.to_h do |action, (_, defaults)|
        value = stored[action]
        valid = value.is_a?(Array) ? value.select { |code| valid_key?(action, code) }.uniq : []
        valid = defaults.dup if !value.is_a?(Array) || (!value.empty? && valid.empty?)
        [action, valid]
      end
      used = []
      keys.each_value { |codes| codes.reject! { |code| used.include?(code) }; used.concat(codes) }
      strength = source['echo_strength']
      strength = 6 unless strength.is_a?(Integer) && ECHO_STRENGTHS.include?(strength)
      {'weapon_name_voice' => source['weapon_name_voice'] == 'speech' ? 'speech' : 'samples', 'keys' => keys,
        'echo' => source['echo'] != false, 'echo_strength' => strength, 'aim_assist' => source['aim_assist'] != false,
        'aim_brake' => source['aim_brake'] != false,
        'character_voices' => CharacterVoices.normalize(source['character_voices']), 'match_log' => source['match_log'] == true}
        .merge(TurnSettings.normalize(source))
    end

    def valid_key?(action, code)
      return false unless ACTIONS.key?(action) && code.is_a?(Integer) && !RESERVED.key?(code)
      return false if code == 0x53 && %w[snap_left snap_right].include?(action)
      return action == 'attack' if [0xA2, 0xA3].include?(code)
      return action == 'reload' if [0xA0, 0xA1].include?(code)
      KEY_NAMES.key?(code) || (0x30..0x39).cover?(code) || (0x41..0x5A).cover?(code)
    end

    def label(action)
      return slot_label(Weapons::KEY_SELECT_COMMANDS.fetch(action)) if action.start_with?('weapon_select_')
      text = GameRoomContent.utf8(_(ACTIONS.fetch(action).first))
      text
    end

    def slot_label(slot)
      names = {'soldier' => _('Soldier'), 'berserker' => _('Berserker'), 'partisan' => _('Partisan'), 'mercenary' => _('Mercenary')}
      choices = Professions::IDS.group_by { |id| Professions.fetch(id)[:slots][slot] }.filter_map do |id, professions|
        next unless id
        weapon = GameRoomContent.utf8(_(Weapons.fetch(id).name))
        GameRoomContent.utf8(_('%{weapon} (%{professions})')) % {weapon: weapon,
          professions: professions.map { |profession| GameRoomContent.utf8(names.fetch(profession)) }.join(', ')}
      end
      GameRoomContent.utf8(_('Select %{weapon}')) % {weapon: choices.join('; ')}
    end

    def key_name(code)
      return GameRoomContent.utf8(p_('Keyboard key', 'Pause')) if code == 0x13
      return GameRoomContent.utf8(_(CAPTURE_KEY_NAMES[code])) if CAPTURE_KEY_NAMES.key?(code)
      return code.chr(Encoding::UTF_8) if (0x30..0x39).cover?(code) || (0x41..0x5A).cover?(code)
      return GameRoomContent.utf8("F#{code - 0x6F}") if (0x70..0x87).cover?(code)
      return GameRoomContent.utf8(_('Numpad %{number}')) % {number: code - 0x60} if (0x60..0x69).cover?(code)
      if (0x92..0x96).cover?(code) || [0xE1, 0xE3, 0xE4, 0xE6].include?(code) || (0xE9..0xF5).cover?(code)
        return GameRoomContent.utf8(_('OEM key %{code}')) % {code: format('0x%02X', code)}
      end
      GameRoomContent.utf8(_('Unknown key %{code}')) % {code: format('0x%02X', code)}
    end

    def refusal(action, code)
      return nil if valid_key?(action, code)
      function = if RESERVED.key?(code)
        _(RESERVED.fetch(code))
      elsif code == 0x53 && %w[snap_left snap_right].include?(action)
        "Shift+S: #{GameRoomContent.utf8(_('read frags and deaths'))}"
      elsif [0xA2, 0xA3].include?(code)
        _('Attack only')
      elsif [0xA0, 0xA1].include?(code)
        _('Reload only')
      else
        _('Unsupported key')
      end
      GameRoomContent.utf8(_('Key %{key} is reserved: %{function}.')) %
        {key: key_name(code), function: GameRoomContent.utf8(function)}
    end
  end
end
