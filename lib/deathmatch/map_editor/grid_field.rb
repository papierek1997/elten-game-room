require_relative '../../game_room_ui'
require_relative 'labels'

module GameRoomDeathmatch
  module MapEditor
    class GridField < Button
      using GameRoomLocalization::Translations
      include Labels
      attr_accessor :on_command

      def initialize(label)
        super(label)
        GameRoomContextHelp.replace([self], bindings.map do |_, _, _, key, action|
          GameRoomContextHelp.shortcut_tip(key, action)
        end)
      end

      def bindings
        @bindings ||= [
          [0x25, false, :left, 'Left', _('Move left')],
          [0x27, false, :right, 'Right', _('Move right')],
          [0x26, false, :up, 'Up', _('Move up')],
          [0x28, false, :down, 'Down', _('Move down')],
          [0x25, true, :left_fast, 'Ctrl+Left', _('Move ten cells left')],
          [0x27, true, :right_fast, 'Ctrl+Right', _('Move ten cells right')],
          [0x26, true, :up_fast, 'Ctrl+Up', _('Move ten cells up')],
          [0x28, true, :down_fast, 'Ctrl+Down', _('Move ten cells down')],
          [0x24, false, :home, 'Home', _('Move to the beginning of the row')],
          [0x23, false, :end, 'End', _('Move to the end of the row')],
          [0x43, false, :read_cell, 'C', _('Read coordinates, tile and objects')],
          [0x20, false, :paint, 'Space', _('Paint the current cell')],
          [0x0D, false, :rectangle, 'Enter', _('Fill the marked rectangle')],
          [0x54, false, :palette, 'T', _('Choose a tile with sound preview')],
          [0x5A, false, :auto_draw, 'Z', _('Toggle automatic drawing')],
          [0x58, false, :auto_palette, 'X', _('Choose a tile and turn on automatic drawing')],
          [0x31, false, :first_corner, '1', _('Set the first rectangle corner')],
          [0x32, false, :last_corner, '2', _('Set the second rectangle corner')],
          [0x52, false, :delete, 'R', _('Remove objects at this cell')],
          [0xBE, false, :row, '.', _('Fill the current row')],
          [0xBC, false, :column, ',', _('Fill the current column')],
          [0xBA, false, :unused, ';', _('Fill only unused cells')],
          [0x4D, false, :jump, 'M', _('Jump to coordinates')],
          [0x49, false, :resize, 'I', _('Change map dimensions')],
          [0x44, false, :door, 'D', _('Place or remove a door')],
          [0x47, false, :ambient, 'G', _('Place an ambient sound')],
          [0x4C, false, :loot, 'L', _('Extra items')],
          [0x4E, false, :rename, 'N', _('Rename map')],
          [0xBF, false, :open, '/', _('Open map')],
          [0x43, :shift, :information, 'Shift+C', _('Map information')],
          [0x2E, false, :delete, 'Delete', _('Remove objects at this cell')],
          [0x5A, true, :undo, 'Ctrl+Z', _('Undo the last map edit')],
          [0x53, true, :save, 'Ctrl+S', _('Save map')],
          [0x4E, true, :new_map, 'Ctrl+N', _('New map')],
          [0x4F, true, :open, 'Ctrl+O', _('Open map')],
          [0x48, false, :guide, 'H', _('How to create maps')]
        ].map(&:freeze).freeze
      end

      def update
        super
        bindings.each do |code, control, command, _key, _label|
          pressed = (0x23..0x28).include?(code) ? key_pressed?(code) : key_first_pressed?(code)
          next unless pressed
          required = control == :shift ? [:shift] : (control ? [:control] : [])
          modifiers = [:control, :shift, :option, :command].select { |modifier| keyboard_modifier_held_when_pressed?(code, modifier) }
          next unless modifiers == required
          @on_command&.call(command)
          break
        end
      end

      def key_processed(key)
        return true if %w[left right up down home end].include?(key.to_s.sub(/\Akey_/, ''))
        super
      end
    end
  end
end
