require_relative 'screen'

module GameRoomDeathmatch
  module MapEditor
    class Library
      using GameRoomLocalization::Translations
      include Labels

      def initialize(program)
        @program = program
        @storage = Storage.new(program)
        @preview = Preview.new(program)
        @dialogs = Dialogs.new(program, @preview)
      end

      def wait
        loop do
          action = @dialogs.choose(_('Deathmatch map editor'), [_('New map'), _('Open my map'), _('Open original RTR map as a copy'), _('How to create maps'), _('Close')])
          break if action.nil? || action == 4
          next @dialogs.guide if action == 3
          open_action(action)
        end
      ensure
        @preview.close
      end

      private

      def open_action(action)
        result = case action
        when 0
          document = @dialogs.new_document
          [document, nil] if document
        when 1 then @dialogs.open_document(@storage)
        when 2 then builtin_copy
        end
        return unless result
        document, path = result
        Screen.new(document, program: @program, storage: @storage, path: path).wait
      rescue ArgumentError, IOError, SystemCallError => error
        @dialogs.message(error_text(error))
      end

      def builtin_copy
        records = MapData::RECORDS.reject { |data| data[:generation] }.sort_by { |data| [data[:name].downcase, data[:id]] }
        index = @dialogs.choose(_('Open original RTR map as a copy'), records.map do |data|
          GameRoomContent.utf8(data[:name]) + ' (' + GameRoomContent.utf8(data[:source_file]) + ')'
        end)
        return if index.nil?
        document = Document.parse(RTRMapImporter.rebuild(records[index]))
        document.mark_unsaved
        [document, nil]
      end
    end
  end
end
