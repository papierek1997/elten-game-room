# encoding: UTF-8

require_relative "server_store"
require_relative "warsaw_date"
require_relative 'attempt_list_view'

require_relative "../../lib/game_room_localization"
require_relative "../../lib/game_room_availability"

module GameRoomGames
  using GameRoomLocalization::Translations
  # Event-driven leaderboard presentation. Persistent queries live in
  # KrowaServerStore; this class only owns forms and user-facing formatting.
  class KrowaLeaderboardClient
    def initialize(program, game, store: nil, server_tables: nil, definition: nil, unavailable: nil)
      @program = program
      @game = game
      @definition = definition
      @unavailable = unavailable || -> { GameRoomAvailability.unavailable(:rankings, tables: server_tables) if server_tables }
      @store = store || KrowaServerStore.new(
        server_tables: server_tables,
        bank: KrowaWordBank.default,
        user: Session.name,
        program: @program
      )
    end

    def run
      unless @store.available?
        alert(@unavailable.call || _("Could not connect to the Krowa leaderboard."))
        return
      end

      index = 0
      options = [
        _("Search for a word"),
        _("Daily Krowa leaderboard"),
        tower_ranking_title(:solo),
        tower_ranking_title(:team)
      ]
      loop do
        action = nil
        list = ListBox.new(options, header: _("Krowa leaderboards"), index: index, quiet: true)
        open_button = Button.new(_("Open"))
        back_button = Button.new(_("Back"))
        form = GameRoomUI::Form.new([list, open_button, back_button], program: @program, quiet: true)
        form.accept_button = open_button
        form.cancel_button = back_button
        form.hide(open_button)
        form.hide(back_button)
        open_button.on(:press) { index = list.index.to_i; action = :open; form.resume }
        back_button.on(:press) { action = :back; form.resume }
        form.wait
        return if action != :open

        case index
        when 0 then search_words
        when 1 then show_daily_dates
        when 2 then show_tower_ranking(:solo)
        when 3 then show_tower_ranking(:team)
        end
      end
    end

    def show_word_ranking(word)
      normalized = @game.normalize_word(word)
      results = network(_("Loading word leaderboard")) { @store.word_ranking(normalized) }
      return if results == nil

      previous_attempts = nil
      previous_rank = 0
      rows = results.each_with_index.map do |result, index|
        attempts = result["attempts"].to_i
        rank = attempts == previous_attempts ? previous_rank : index + 1
        previous_attempts = attempts
        previous_rank = rank
        [rank.to_s, result["__insertion_user"].to_s, attempts.to_s,
          score_date(result["first_result_at"])]
      end
      show_table(
        [_('Place'), _('User'), _('Attempts'), _('First result')],
        rows,
        header: _("Leaderboard: %{word}") % {word: normalized},
        empty_label: _("No published results"),
        selectable: false,
        definition_word: normalized,
        attempts: ->(index) do
          result = results[index]
          load_attempt_list { @store.word_attempt_list(normalized, user: result['__insertion_user'], attempts: result['attempts']) } if result
        end
      )
    end

    def publish_word(word, attempts, words: nil)
      result = network(_("Publishing result")) { @store.publish_word(word, attempts, words: words) }
      return false if result.nil?
      case result
      when :history_unavailable
        alert(_("Attempt lists are not enabled on the server yet. You can publish the result without the list."))
        false
      when :published
        alert(_("Result published."))
        show_word_ranking(word)
        true
      when :unchanged
        alert(_("The server already has the same or a better result."))
        show_word_ranking(word)
        true
      else
        alert(@unavailable.call || _("Could not publish the result."))
        false
      end
    end

    def publish_daily(date_id, attempts, words: nil)
      result = network(_("Publishing Daily Krowa result")) { @store.publish_daily(date_id, attempts, words: words) }
      return false if result.nil?
      case result
      when :history_unavailable
        alert(_("Attempt lists are not enabled on the server yet. You can publish the result without the list."))
        false
      when :published
        alert(_("Daily Krowa result published."))
        show_daily_ranking(date_id)
        true
      when :unchanged
        alert(_("The server already has the same or a better result."))
        show_daily_ranking(date_id)
        true
      else
        alert(@unavailable.call || _("Could not publish the Daily Krowa result."))
        false
      end
    end

    def publish_tower(run_code:, participants:, rounds:, finished: true, valid: nil)
      result = network(_("Publishing Word Tower result")) do
        @store.publish_tower(run_code: run_code, participants: participants, rounds: rounds, valid: valid)
      end
      return false if result.nil?
      return false if valid && !valid.call
      mode = participants.one? ? :solo : :team
      case result
      when :history_unavailable
        alert(_("Attempt lists are not enabled on the server yet. You can publish the result without the list."))
        false
      when :history_conflict
        alert(_("Some rounds were already saved without attempt lists. You can only publish this result without the lists."))
        :history_conflict
      when :published
        alert(finished ? _("Word Tower result published.") : _("Word Tower progress published."))
        show_tower_ranking(mode) if finished
        true
      when :unchanged
        if finished
          alert(_("This Word Tower result has already been published."))
          show_tower_ranking(mode)
        end
        true
      else
        alert(@unavailable.call || _("Could not publish the Word Tower result."))
        false
      end
    end

    def close; end

    private

    def confirmed_today
      stamp = GameRoomClock.now
      raise GameRoomNetworkErrors::ClockUnavailable, "Unconfirmed server time" unless GameRoomClock.synchronized?
      GameRoomKrowa::WarsawDate.today_id(clock: -> { Time.at(stamp).utc })
    end

    def show_daily_dates
      today = network(_("Checking server date")) { confirmed_today }
      return if today == nil

      loaded = network(_("Loading Daily Krowa dates")) do
        dates = ([today] + @store.daily_days.select { |date| date <= today }).uniq.sort.reverse
        [dates, daily_date_rows(dates, today)]
      end
      return if loaded == nil
      dates, rows = loaded
      browse_table([_('Date'), _('Word')], rows, header: _("Daily Krowa leaderboard"),
        empty_label: _("No daily results"), definition_word: ->(position) {
          word = rows[position] && rows[position][1].to_s
          word unless word.to_s.empty?
        }) { |selected| show_daily_ranking(dates[selected], today: today) }
    end

    def show_daily_ranking(date_id, today: nil)
      date = date_id.to_s
      loaded = network(_("Loading Daily Krowa leaderboard")) do
        # A direct post-publication view also needs confirmed server time
        # before an old solution can be revealed.
        today ||= confirmed_today
        results = @store.daily_ranking(date)
        header, word = daily_ranking_details(date, today)
        [results, header, word]
      end
      return if loaded == nil
      results, header, word = loaded

      previous_attempts = nil
      previous_rank = 0
      rows = results.each_with_index.map do |result, index|
        attempts = result["attempts"].to_i
        rank = attempts == previous_attempts ? previous_rank : index + 1
        previous_attempts = attempts
        previous_rank = rank
        [rank.to_s, result["__insertion_user"].to_s, attempts.to_s]
      end
      show_table(
        [_('Place'), _('User'), _('Attempts')], rows,
        header: header, empty_label: _("No published results"), selectable: false,
        definition_word: word,
        attempts: ->(index) do
          result = results[index]
          if result
            load_attempt_list { @store.daily_attempt_list(date, user: result['__insertion_user'],
              attempts: result['attempts'], today: confirmed_today) }
          end
        end
      )
    end

    def daily_date_rows(dates, today)
      words = @store.daily_words(dates, today: today)
      dates.map { |date| [date, words[date].to_s] }
    end

    def daily_ranking_header(date, today)
      daily_ranking_details(date, today).first
    end

    def daily_ranking_details(date, today)
      word = @store.daily_word(date, today: today) if date < today
      header = word ? _("Daily Krowa: %{date}, %{word}") % {date: date, word: word} : _("Daily Krowa: %{date}") % {date: date}
      [header, word]
    end

    def search_words
      query = nil
      input = EditBox.new(_("Word or word fragment"), text: "", quiet: true, max_length: 32)
      search_button = Button.new(_("Search"))
      cancel_button = Button.new(_("Cancel"))
      form = GameRoomUI::Form.new([input, search_button, cancel_button], program: @program, quiet: true)
      form.accept_button = search_button
      form.cancel_button = cancel_button
      search_button.on(:press) { query = input.text.to_s; form.resume }
      cancel_button.on(:press) { form.resume }
      form.wait
      return if query == nil

      needle = @game.normalize_word(query)
      if needle.empty?
        alert(_("Enter a word or word fragment."))
        return
      end
      words = network(_("Searching words")) do
        @store.search_ranked_words(needle, today: confirmed_today)
      end
      return if words == nil
      show_word_browser(words, header: _("Search results: %{query}") % {query: needle})
    end

    def show_word_browser(words, header:)
      rows = words.map do |row|
        ranking = row['daily_date'] ? _("Daily Krowa: %{date}") % {date: row['daily_date']} : _("Word leaderboard")
        [row["word"].to_s, ranking, row["best_attempts"].to_i.to_s,
          row["result_count"].to_i.to_s, score_date(row["last_result_at"])]
      end
      browse_table(
        [_('Word'), _('Leaderboard'), _('Best result'), _('Results'), _('Last update')],
        rows, header: header, empty_label: _("No matching words")
      ) do |selected|
        row = words[selected]
        row['daily_date'] ? show_daily_ranking(row['daily_date']) : show_word_ranking(row['word'])
      end
    end

    def tower_ranking_title(mode)
      mode == :solo ? _("Solo Word Tower leaderboard") : _("Team Word Tower leaderboard")
    end

    def show_tower_ranking(mode)
      results = network(_("Loading Word Tower leaderboard")) { @store.tower_ranking(mode: mode) }
      return if results == nil

      solo = mode == :solo
      previous_rounds = nil
      previous_rank = 0
      rows = results.each_with_index.map do |result, index|
        rounds = result["rounds"].to_i
        rank = rounds == previous_rounds ? previous_rank : index + 1
        previous_rounds = rounds
        previous_rank = rank
        names = @store.participants_from(result)
        names = [result["__insertion_user"].to_s] if names.empty?
        row = [rank.to_s, names.join(", "), rounds.to_s]
        row << (KrowaTowerScore.in_progress?(result['run_code']) ? _("In progress") : _("Finished")) if solo
        row << score_date(result["__insertion_time"])
      end
      columns = [_('Place'), solo ? _('Player') : _('Participants'), _('Rounds')]
      columns << _('Status') if solo
      columns << _('Date')
      browse_table(columns, rows, header: tower_ranking_title(mode),
        empty_label: _("No results")) { |selected| show_tower_details(results[selected]) }
    end

    def show_tower_details(result)
      rounds = network(_("Loading Word Tower rounds")) do
        @store.published_tower_rounds(result)
      end
      return if rounds == nil

      rows = rounds.map do |round|
        [round["round"].to_i.to_s, round["word"].to_s,
          round["attempts"].to_i.to_s, round["solved"].to_i == 1 ? _("guessed") : _("not guessed")]
      end
      participants = @store.participants_from(result)
      show_table(
        [_('Round'), _('Word'), _('Attempts'), _('Result')],
        rows,
        header: _("Word Tower: %{participants}") % {participants: participants.join(", ")},
        empty_label: _("No saved rounds"), selectable: false,
        attempts: ->(index) { load_attempt_list { @store.tower_attempt_list(rounds[index]) } if rounds[index] }
      )
    end

    def load_attempt_list
      # Wrap nil so a missing legacy history differs from a failed/cancelled read.
      result = network(_("Loading attempt list")) { [yield] }
      result ? result.first : :failed
    end

    def browse_table(columns, rows, **options)
      index = 0
      while (index = show_table(columns, rows, **options, index: index))
        yield index
      end
    end

    def show_table(columns, rows, header:, empty_label:, selectable: true, attempts: nil, definition_word: nil, index: 0)
      action = nil
      table = TableBox.new(columns, rows, header: header, quiet: true, empty_label: empty_label, index: index)
      open_button = Button.new(selectable ? _("Open") : _("Close"))
      close_button = Button.new(_("Close"))
      controls = selectable ? [table, open_button, close_button] : [table, close_button]
      if attempts
        details = KrowaAttemptListView.new(@game, selection: -> { table.index }) { |index| attempts.call(index) }
        controls.insert(1, details.field)
      end
      form = GameRoomUI::Form.new(controls, program: @program, quiet: true)
      if @definition && definition_word
        form.bind_context do |menu|
          word = definition_word.respond_to?(:call) ? definition_word.call(table.index.to_i) : definition_word
          menu.option(_("Word definition")) { @definition.call(word) } if word
        end
      end
      form.accept_button = selectable ? open_button : close_button
      form.cancel_button = close_button
      form.hide(open_button) if selectable
      form.hide(close_button)
      open_button.on(:press) do
        action = :open if !rows.empty?
        form.resume
      end if selectable
      close_button.on(:press) { form.resume }
      form.wait
      action == :open ? table.index.to_i : nil
    end

    def score_date(value)
      timestamp = value.to_i
      timestamp.positive? ? Time.at(timestamp).strftime("%Y-%m-%d %H:%M") : ""
    rescue StandardError
      ""
    end

    def network(title)
      EltenAPI::Tasks.run(title: title, cancellable: true, show_after: 2) { yield }
    rescue EltenAPI::Tasks::Cancelled
      nil
    rescue StandardError => error
      raise unless error.is_a?(IOError) || error.is_a?(SystemCallError) || GameRoomNetworkErrors.expected?(error)
      Log.warning("Krowa leaderboard: #{error.class}: #{error.message}") if defined?(Log)
      alert(@unavailable.call || _("Could not connect to the Krowa leaderboard."))
      nil
    end
  end
end
