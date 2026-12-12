require_relative 'survival_rankings'
require_relative '../game_room_availability'
require_relative '../game_room_ui'

module GameRoomTyping
  class SurvivalRankingsScreen
    using GameRoomLocalization::Translations

    def initialize(program, server_tables:, store: nil)
      @program, @server_tables = program, server_tables
      @store = store || SurvivalRankings::Store.new(program, server_tables: server_tables)
    end

    def run
      return alert(unavailable_message) unless @store.available_to?
      difficulties = [_('Easy'), _('Medium'), _('Hard')]
      index = 0
      while current? && (index = choose(difficulties, index))
        show_ranking(SurvivalRankings::DIFFICULTIES.fetch(index), difficulties.fetch(index))
      end
    end

    def close; @closed = true; end

    private

    def _(source); GameRoomContent.utf8(super(source)); end

    def current?; !@closed && @store.available_to?; end

    def choose(difficulties, index)
      GameRoomUI.choose_index(_('Survival leaderboards'), difficulties,
        program: @program, index: index, valid: method(:current?))
    end

    def show_ranking(difficulty, label)
      rows = EltenAPI::Tasks.run(title: _('Loading Survival leaderboard'), cancellable: true, show_after: 2) do |_progress, token|
        @store.ranking(difficulty, token: token)
      end
      return unless rows && current?
      table = TableBox.new([_('Place'), _('Player'), _('Correct words')], rows,
        header: _('%{difficulty}: %{ranking}') % {difficulty: label, ranking: _('Survival leaderboards')},
        quiet: true, empty_label: _('No published results'))
      close_button = Button.new(_('Close'))
      form = GameRoomUI::Form.new([table, close_button], program: @program, quiet: true)
      form.close_unless { current? }
      form.accept_button = form.cancel_button = close_button
      form.hide(close_button)
      close_button.on(:press) { form.resume }
      form.wait
    rescue EltenAPI::Tasks::Cancelled
      nil
    rescue SurvivalRankings::Unavailable, EltenLink::Error => error
      Log.warning("Survival leaderboard: #{error.class}") if defined?(Log)
      alert(unavailable_message) if current?
    end

    def unavailable_message
      live = @program.class.server_table_access if @program.class.respond_to?(:server_table_access)
      GameRoomAvailability.unavailable(:rankings, tables: live || @server_tables) || _('The Survival leaderboard could not be loaded.')
    end
  end
end
