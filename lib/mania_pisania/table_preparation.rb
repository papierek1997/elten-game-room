# encoding: UTF-8
require_relative 'text_selection'
require_relative 'shared_text'
require_relative 'text_library_dialog'

module GameRoomTyping
  # Runs on the UI before creating/updating the ordinary PowerGames table.
  class TablePreparation
    using GameRoomLocalization::Translations

    def initialize(program, game)
      @program, @game = program, game
    end

    def alert(message); @program.send(:alert, message); end

    def prepare(options)
      return options unless options['variant'] == 'free' && options['text'] != 'own'
      unless %w[local pasted].include?(options['text'])
        # A preset may refer to an earlier edition. Publish the description of
        # the currently chosen built-in before anyone can join the new table.
        return @game.normalize_options(options.reject { |key, _| TextSelection::KEYS.include?(key) })
      end
      library = TextLibrary.new(@program)
      return options if TextSelection.resolve(options, library)
      alert(_('Choose the text in the table settings before creating or updating the table.'))
      nil
    rescue ArgumentError
      alert(_('The selected text cannot be used. Check its characters and size before choosing it again.'))
      nil
    end

    def start_error(options, players, owner, transport, table)
      return unless options['variant'] == 'free' && TextSelection.descriptor(options)
      item = TextSelection.resolve(options, TextLibrary.new(@program))
      return _('The selected text is no longer available on this computer. Choose it again in the table settings before starting.') unless item
      return unless SharedText.required?(options, players, owner: owner)

      # On trim, the room checkpoint and game start remain. Reserve one
      # further packet per player for results, in addition to the round start.
      limits = transport.game_action_limits(table).dup
      return if limits.empty?
      limits['max_stack_entries'] = limits['max_stack_entries'].to_i - 2 - players.size
      packet = {session_id: 2_000_000_000, actor: players.max_by { |name| JSON.generate(name).bytesize }}
      SharedText.parts(item, game_id: @game.id, round: 0, packet: packet, limits: limits, normalized: true)
      nil
    rescue ArgumentError => error
      GameRoomContent.utf8(error.message)
    end
  end
end
