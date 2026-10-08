require_relative 'dialogs'
require_relative 'grid_field'
require_relative '../custom_maps'

module GameRoomDeathmatch
  module MapEditor
    class Screen
      using GameRoomLocalization::Translations
      include Labels
      attr_reader :document, :x, :y, :field, :path, :auto_draw_enabled, :tile

      def initialize(document, program:, storage:, path: nil)
        @program, @storage = program, storage
        @preview = Preview.new(program)
        @dialogs = Dialogs.new(program, @preview)
        replace_document(document, path)
        @field = GridField.new(cell_text(@document, @x, @y))
        @field.on_command = method(:dispatch)
      end

      def wait
        load_summary
        actions = Button.new(_('Map actions and information'))
        @form = GameRoomUI::Form.new([@field, actions], program: @program, quiet: true)
        actions.on(:press) { menu }
        @form.on(:key_escape) { @form.resume if leave_document? }
        @form.wait
      ensure
        @preview.close
      end

      def dispatch(command)
        case command
        when :left then move(-1, 0)
        when :right then move(1, 0)
        when :up then move(0, 1)
        when :down then move(0, -1)
        when :left_fast then move(-10, 0)
        when :right_fast then move(10, 0)
        when :up_fast then move(0, 10)
        when :down_fast then move(0, -10)
        when :home then move(-@x, 0)
        when :end then move(@document.width - 1 - @x, 0)
        when :read_cell then read_cell
        when :paint then changed(@document.paint(@x, @y, @tile))
        when :palette then @tile = modal { @dialogs.tile(@tile) } || @tile
        when :auto_palette then choose_auto_tile
        when :auto_draw
          @auto_draw_enabled = !@auto_draw_enabled
          speak(@auto_draw_enabled ? _('Automatic drawing on.') : _('Automatic drawing off.'))
        when :first_corner then @first = [@x, @y]; speak(_('First corner set.'))
        when :last_corner then @last = [@x, @y]; speak(_('Second corner set.'))
        when :rectangle then changed(@document.fill_rectangle(@first, @last, @tile))
        when :row then changed(@document.fill_row(@y, @tile))
        when :column then changed(@document.fill_column(@x, @tile))
        when :unused then changed(@document.fill_unused(@tile))
        when :jump then jump
        when :resize then resize
        when :door then @document.toggle_door(@x, @y); read_cell
        when :ambient then ambient
        when :delete then @document.remove_entities(@x, @y); read_cell
        when :undo then undo
        when :save then save
        when :new_map then new_map
        when :open then open_map
        when :rename then rename
        when :loot then loot
        when :information then information
        when :guide then modal { @dialogs.guide }
        end
      rescue ArgumentError, IOError, SystemCallError => error
        modal { @dialogs.message(error_text(error)) }
      ensure
        refresh_label
      end

      private

      def replace_document(document, path)
        @document, @path, @x, @y = document, path, 0, 0
        @tile, @auto_tile, @auto_draw_enabled = '1', '1', false
        @first = @last = nil
      end

      def refresh_label
        @field.label = cell_text(@document, @x, @y) if @field
      end

      def read_cell
        refresh_label
        speak(@field.label)
      end

      def move(dx, dy)
        x, y = (@x + dx).clamp(0, @document.width - 1), (@y + dy).clamp(0, @document.height - 1)
        if x == @x && y == @y
          @preview.boundary
          return
        end
        @x, @y = x, y
        @document.paint(x, y, @auto_tile) if @auto_draw_enabled && @document.tile_at(x, y) == '-1'
        refresh_label
        door = @document.entities_at(x, y).find { |entry| entry[:category] == 6 }
        door ? @preview.door(door[:label]) : @preview.tile(@document.tile_at(x, y))
      end

      def changed(count)
        refresh_label
        speak(_('Changed cells: %{count}. %{cell}') % {count: count, cell: @field.label})
        @preview.tile(@document.tile_at(@x, @y))
      end

      def choose_auto_tile
        tile = modal { @dialogs.tile(@auto_tile) }
        return unless tile
        @auto_tile, @auto_draw_enabled = tile, true
        @document.paint(@x, @y, tile) if @document.tile_at(@x, @y) == '-1'
        refresh_label
        speak(_('Automatic drawing on: %{tile}. Moving paints unused cells; Z turns it off.') % {tile: tile_label(tile)})
        @preview.tile(tile)
      end

      def jump
        values = modal { @dialogs.input(_('Jump to coordinates'), [[_('X coordinate'), @x], [_('Y coordinate'), @y]]) }
        return unless values
        x, y = values.map { |text| @dialogs.integer(text, :coordinates) }
        @document.tile_at(x, y)
        @x, @y = x, y
        read_cell
      end

      def resize
        values = modal do
          @dialogs.input(_('Change map dimensions'), [[_('Width in cells'), @document.width], [_('Height in cells'), @document.height]])
        end
        return unless values
        width, height = values.map { |text| @dialogs.integer(text, :dimensions) }
        loss = @document.resize_loss(width, height)
        if loss.values.any?(&:positive?)
          accepted = modal { @dialogs.confirm(_('Shrinking removes %{cells} cells and %{entities} objects. Continue?') % loss) }
          return unless accepted
        end
        @document.resize(width, height, allow_loss: true)
        @x, @y = @x.clamp(0, width - 1), @y.clamp(0, height - 1)
        @first = @last = nil
        read_cell
      end

      def ambient
        id = modal { @dialogs.ambient }
        return unless id
        @document.add_ambient(@x, @y, id)
        read_cell
      end

      def undo
        if @document.undo
          @x, @y = @x.clamp(0, @document.width - 1), @y.clamp(0, @document.height - 1)
          @first = @last = nil
          read_cell
        else
          speak(_('No map edit to undo.'))
        end
      end

      def save
        @path = @storage.save(@document, path: @path)
        speak(_('Map saved: %{path}') % {path: GameRoomContent.utf8(@path)})
        true
      rescue ArgumentError, IOError, SystemCallError => error
        modal { @dialogs.message(error_text(error)) }
        false
      end

      def leave_document?
        return true unless @document.dirty?
        answer = modal { @dialogs.choose(_('Save changes to this map?'), [_('Cancel'), _('Save'), _('Discard changes')]) }
        answer == 2 || (answer == 1 && save)
      end

      def new_map
        return unless leave_document?
        document = modal { @dialogs.new_document }
        replace_document(document, nil) if document
        read_cell
      end

      def open_map
        return unless leave_document?
        result = modal { @dialogs.open_document(@storage) }
        if result
          replace_document(*result)
          load_summary
        end
        read_cell
      end

      def load_summary
        return unless @document.load_warnings > 0
        modal { @dialogs.message(_('Map loaded with %{count} warnings. Unknown tiles and unrecognized object records are preserved.') % {count: @document.load_warnings}) }
      end

      def rename
        values = modal { @dialogs.input(_('Rename map'), [[_('Map name'), @document.name]]) }
        @document.rename(values.first) if values
      end

      def loot
        values = modal { @dialogs.input(_('Extra items'), [[_('Extra items'), @document.loot]]) }
        @document.set_loot(@dialogs.integer(values.first, :loot)) if values
      end

      def information
        info = @document.info
        message = _('Map: %{name}. Width: %{width}, height: %{height}. Walkable cells: %{walkable}. Largest connected area: %{largest}. Recommended players: %{recommended_min} to %{recommended_max}. Eight valid spawn positions: %{spawns}. Objects: %{entities}. Warnings: %{warnings}.') %
          info.merge(name: @document.name, spawns: info[:eight_players] ? _('Yes') : _('No'))
        entry = CustomMaps.build(@document.serialize)
        message += ' ' + (_('Online play: %{status}. Compressed map data: %{size} of %{limit} bytes. Cell limit: %{cells}.') %
          {status: entry.error ? _('Does not fit or is not playable') : _('Fits'), size: entry.compressed_bytes,
           limit: CustomMaps::MAX_COMPRESSED_BYTES, cells: CustomMaps::MAX_CELLS})
        modal { @dialogs.message(message) }
      end

      def menu
        entries = {guide: _('How to create maps'), save: _('Save map'), new_map: _('New map'), open: _('Open map'), rename: _('Rename map'),
          loot: _('Extra items'), resize: _('Change map dimensions'), information: _('Map information')}
        index = modal { @dialogs.choose(_('Map actions and information'), entries.values) }
        dispatch(entries.keys[index]) unless index.nil?
      end

      def modal
        @preview.close
        yield
      ensure
        EltenAPI::KeyboardState.clear_current_frame
        refresh_label
        @field.focus if @field
      end
    end
  end
end
