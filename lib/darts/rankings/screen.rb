require_relative 'result'
require_relative '../preferences'
require_relative 'time_text'
require_relative '../../game_room_ui'

module GameRoomDartsRankings
  class Screen
    using GameRoomLocalization::Translations

    def initialize(program:, game:, service:, unavailable: -> { nil })
      @program, @game, @service = program, game, service
      @closed = false
      @scope = GameRoomUI.login_scope(program)
      @unavailable = unavailable
    end

    def run
      if !@service || @unavailable.call
        alert(text(unavailable_message))
        return
      end
      difficulty_index = 0
      while current?
        difficulties = difficulty_choices
        difficulty_index = choose(difficulties.map(&:last), header: _('Darts difficulty'), index: difficulty_index)
        break if difficulty_index == nil
        category_index = 0
        while current?
          categories = category_choices
          category_index = choose(categories.map(&:last), header: _('Ranking type'), index: category_index)
          break if category_index == nil
          show_ranking(difficulties.fetch(difficulty_index).first, categories.fetch(category_index).first)
        end
      end
    end

    def close; @closed = true; end

    private

    def current?
      !@closed && @scope.call && !@unavailable.call
    end

    def choose(options, header:, index: 0)
      GameRoomUI.choose_index(header, options, program: @program, index: index, valid: method(:current?))
    end

    def show_ranking(difficulty, category)
      values = EltenAPI::Tasks.run(title: text(_('Loading Darts ranking')), cancellable: true, show_after: 2) do |_progress, token|
        @service.store.ranking(difficulty: difficulty, category: category, limit: DISPLAY_LIMIT, cancellation_token: token)
      end
      return unless values && current?
      rows = values.map do |row|
        score = if category == 'triple'
          row.fetch('best_round_score').to_s
        else
          format('%.2f', row.fetch('total_score').fdiv(row.fetch('throw_count')))
        end
        time_ms = category == 'triple' ? row.fetch('best_round_time_ms') : row.fetch('total_time_ms').fdiv(row.fetch('throw_count'))
        [row.fetch('place').to_s, text(row.fetch('user')), score, TimeText.short(time_ms), score_date(row.fetch('played_at'))]
      end
      table = TableBox.new([_('Place'), _('Player'), _('Score'), _('Time'), _('Date')].map { |label| text(label) }, rows,
        header: text(_('%{difficulty}: %{ranking}')) % {difficulty: text(difficulty_label(difficulty)), ranking: text(category_label(category))},
        empty_label: text(_('No results')), quiet: true)
      close_button = Button.new(text(_('Close')))
      form = GameRoomUI::Form.new([table, close_button], program: @program, quiet: true)
      form.close_unless { current? }
      form.accept_button = form.cancel_button = close_button
      form.hide(close_button)
      close_button.on(:press) { form.resume }
      form.wait
    rescue EltenAPI::Tasks::Cancelled
      nil
    rescue StandardError => error
      Log.warning("Darts ranking: #{error.class}: #{error.message}") if defined?(Log)
      alert(text(unavailable_message)) if current?
    end

    def unavailable_message
      @unavailable.call || _('The Darts ranking could not be loaded. Check your connection and try again.')
    end

    def difficulty_choices
      local = GameRoomDarts::Preferences.read(@program)['unlocked_difficulty']
      remote = @service&.highest_unlocked_difficulty
      unlocked = GameRoomDarts::Difficulty.unlocked_ids(GameRoomDarts::Difficulty.highest(local, remote))
      unlocked.map { |value| [value, @game.difficulty_label(value)] } + [['progressive', _('Progressive game')]]
    end

    def category_choices
      [['triple', _('Best three-dart round')], ['average', _('Best average score')]]
    end

    def difficulty_label(value); difficulty_choices.to_h.fetch(value); end
    def category_label(value); category_choices.to_h.fetch(value); end
    def text(value); GameRoomContent.utf8(value.to_s); end
    def score_date(value); Time.at(value).strftime('%Y-%m-%d %H:%M'); rescue StandardError; ''; end
  end
end
