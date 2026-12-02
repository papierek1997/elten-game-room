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
      while (index = choose(difficulties, index))
        show_ranking(SurvivalRankings::DIFFICULTIES.fetch(index), difficulties.fetch(index))
      end
    end

    def close; end

    private

    def _(source); GameRoomContent.utf8(super(source)); end

    def choose(difficulties, index)
      list = ListBox.new(difficulties, header: _('Survival leaderboards'), index: index, quiet: true)
      open_button, back = Button.new(_('Open')), Button.new(_('Back'))
      form = GameRoomUI::Form.new([list, open_button, back], program: @program, quiet: true)
      form.accept_button, form.cancel_button = open_button, back
      form.hide(open_button)
      form.hide(back)
      selected = nil
      open_button.on(:press) { selected = list.index; form.resume }
      back.on(:press) { form.resume }
      form.wait
      selected
    end

    def show_ranking(difficulty, label)
      rows = EltenAPI::Tasks.run(title: _('Loading Survival leaderboard'), cancellable: true, show_after: 2) do |_progress, token|
        @store.ranking(difficulty, token: token)
      end
      return unless rows && @store.available_to?
      table = TableBox.new([_('Place'), _('Player'), _('Correct words')], rows,
        header: _('%{difficulty}: %{ranking}') % {difficulty: label, ranking: _('Survival leaderboards')},
        quiet: true, empty_label: _('No published results'))
      close_button = Button.new(_('Close'))
      form = GameRoomUI::Form.new([table, close_button], program: @program, quiet: true)
      form.accept_button = form.cancel_button = close_button
      form.hide(close_button)
      close_button.on(:press) { form.resume }
      form.wait
    rescue EltenAPI::Tasks::Cancelled
      nil
    rescue SurvivalRankings::Unavailable, EltenLink::Error => error
      Log.warning("Survival leaderboard: #{error.class}") if defined?(Log)
      alert(unavailable_message)
    end

    def unavailable_message
      GameRoomAvailability.unavailable(:rankings, tables: @server_tables) || _('The Survival leaderboard could not be loaded.')
    end
  end
end
