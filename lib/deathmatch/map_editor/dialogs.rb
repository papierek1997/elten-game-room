require_relative 'storage'
require_relative 'preview'
require_relative '../../game_room_ui'
require_relative '../../readme_view'

module GameRoomDeathmatch
  module MapEditor
    class Dialogs
      using GameRoomLocalization::Translations
      include Labels
      GUIDE_HEADINGS = ['## Edytor map Deathmatcha', '## Deathmatch map editor'].freeze

      def initialize(program, preview)
        @program, @preview = program, preview
      end

      def choose(title, labels, index: 0, preview: nil)
        return nil if labels.empty?
        list = ListBox.new(labels, header: title, index: index, quiet: true)
        form = GameRoomUI::Form.new([list], program: @program, quiet: true)
        result = nil
        list.on(:select) { result = list.index; form.resume }
        if preview
          list.on(:key_space) { preview.call(list.index) if list.send(:key_first_pressed?, :key_space) }
          list.on(:move) { preview.call(list.index) }
          GameRoomContextHelp.replace([list], [GameRoomContextHelp.shortcut_tip('Space', _('Preview sound')),
            GameRoomContextHelp.shortcut_tip('Enter', _('Confirm')), GameRoomContextHelp.shortcut_tip('Escape', _('Cancel'))])
        end
        form.on(:key_escape) { form.resume }
        preview.call(list.index) if preview
        form.wait
        result
      ensure
        @preview.close
      end

      def input(title, entries)
        fields = entries.map { |label, value| EditBox.new(label, text: value.to_s, quiet: true) }
        save, cancel = Button.new(_('Confirm')), Button.new(_('Cancel'))
        form = GameRoomUI::Form.new(fields + [save, cancel], program: @program, quiet: true)
        fields.first.header = title + '. ' + entries.first.first
        form.accept_button, form.cancel_button = save, cancel
        result = nil
        save.on(:press) { result = fields.map(&:text); form.resume }
        cancel.on(:press) { form.resume }
        form.wait
        result
      end

      def message(text)
        field = GameRoomUI::HelpText.new('', type: EditBox::Flags::ReadOnly | EditBox::Flags::MultiLine, text: text, quiet: true)
        close = Button.new(_('Close'))
        form = GameRoomUI::Form.new([field, close], program: @program, quiet: true)
        form.accept_button = form.cancel_button = close
        close.on(:press) { form.resume }
        form.wait
      end

      def confirm(text)
        choose(text, [_('No'), _('Yes')]) == 1
      end

      def guide
        view = GameRoomReadmeView.new(_('How to create maps'), text: guide_text)
        close = Button.new(_('Close'))
        form = GameRoomUI::Form.new([view, close], program: @program, quiet: true)
        form.cancel_button = close
        close.on(:press) { form.resume }
        form.wait
      end

      def guide_text
        [GameRoomReadmeView.path, GameRoomReadmeView.path('en')].uniq.each do |relative|
          path = @program.respond_to?(:asset_path, true) ? @program.send(:asset_path, relative) : nil
          next unless path && File.file?(path)
          text = GameRoomContent.utf8(File.binread(path)).gsub("\r\n", "\n")
          GUIDE_HEADINGS.each do |heading|
            section = text[/^#{Regexp.escape(heading)}\n.*?(?=^## |\z)/m]
            return section.rstrip + "\n" if section
          end
        end
        _('The map editor guide could not be found.')
      end

      def tile(current)
        index = choose(_('Tile palette'), Document::TILES.map { |token| tile_label(token) },
          index: Document::TILES.index(current) || 0, preview: ->(n) { @preview.tile(Document::TILES[n]) })
        Document::TILES[index] unless index.nil?
      end

      def ambient
        ids = Audio::AMBIENT_IDS
        index = choose(_('Ambient sound'), ids.map { |id| _('Ambient: %{name}') % {name: id} },
          preview: ->(n) { @preview.ambient(ids[n]) })
        ids[index] unless index.nil?
      end

      def new_document
        values = input(_('New map'), [[_('Map name'), ''], [_('Width in cells'), '20'],
          [_('Height in cells'), '20'], [_('Extra items'), '0']])
        return unless values
        Document.new(name: values[0], width: integer(values[1], :dimensions),
          height: integer(values[2], :dimensions), loot: integer(values[3], :loot))
      end

      def open_document(storage)
        paths = storage.paths
        index = choose(_('Open map'), [_('Open another DAT file')] + paths.map { |path| GameRoomContent.utf8(File.basename(path)) })
        return if index.nil?
        if index.zero?
          values = input(_('Open another DAT file'), [[_('Full path to the DAT file'), '']])
          return unless values
          path = values.first
        else
          path = paths.fetch(index - 1)
        end
        [storage.load(path), storage.local?(path) ? File.expand_path(path) : nil]
      end

      def integer(text, code)
        raise Error.new(code) unless text.match?(/\A[0-9]+\z/)
        text.to_i
      end
    end
  end
end
