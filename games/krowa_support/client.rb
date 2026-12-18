# encoding: UTF-8

require_relative "../../lib/game_audio"
require_relative "leaderboards"
require_relative "server_store"
require_relative "sjp_definition_provider"
require_relative "profile"
require_relative 'attempt_list_view'
require_relative "private_reveal"
require_relative '../../lib/krowa_word_proposals'
require_relative '../../lib/krowa_tower_publication'

require_relative "../../lib/game_room_localization"

module GameRoomGames
  using GameRoomLocalization::Translations
  # Local presentation/services adapter. No rooms, polling or multiplayer
  # writes: every move still goes through GameScreen and GameRepository.
  class KrowaClient
    class DefinitionAnnouncement
      def initialize(task, &announce)
        @task, @announce = task, announce
      end

      def finished?
        return true unless @announce
        return false if @task && !@task.done?

        announce = @announce
        outcome = @task&.take
        close
        announce.call(outcome)
        true
      end

      def close
        @task&.close
        @task = @announce = nil
      end
    end
    private_constant :DefinitionAnnouncement

    def initialize(program, game, server_tables: nil, transport: nil)
      @program, @game = program, game
      @server_tables = server_tables
      @private_reveal = KrowaPrivateReveal.new(game, transport)
      @audio = GameRoomAudio.new(program, game_id: game.id)
      @definitions = GameRoomKrowa::SjpDefinitionProvider.new
      @shown_words = {}
      @daily_recorded = {}
      @publication_offered = {}
    end

    def start
      prepare_local_services
      @tower_notice_valid = GameRoomUI.login_scope(@program)
      true
    rescue StandardError => error
      Log.warning("Krowa services: #{error.class}") if defined?(Log)
      alert(_("Could not load Krowa settings. Please try again."))
      false
    end

    def run
      prepare_local_services
      @leaderboards.run
    end

    def open_gallery(replay: @last_replay)
      return gallery_unavailable if replay && !replay.finished?
      prepare_local_services
      gallery_dialog
    end

    def show_settings
      prepare_local_services
      settings_dialog
    end

    def prepare_local_services
      return true if @profile && @server_store && @leaderboards

      @profile = KrowaProfile.new(@program, user: Session.name)
      @server_store = KrowaServerStore.new(
        server_tables: @server_tables,
        bank: KrowaWordBank.default,
        user: Session.name,
        program: @program
      )
      @leaderboards = KrowaLeaderboardClient.new(@program, @game, store: @server_store,
        unavailable: -> { GameRoomAvailability.unavailable(:rankings, tables: @server_tables) },
        definition: ->(word) { definition_dialog(word) })
      true
    end

    def refresh_due?; @private_reveal.due?; end

    def tick
      @audio.update(@music_asset) if @music_asset
    end

    def context_data
      {"dictionary" => @profile ? @profile.data["dictionary"] : []}
    end

    def before_wait(replay, viewer)
      @last_replay = replay
      @music_asset = @game.background_music(replay)
      @audio.update(@music_asset)
      @profile&.observe(replay)
      record_daily_completion(replay, viewer)
    rescue StandardError => error
      Log.warning("Krowa local profile: #{error.class}: #{error.message}") if defined?(Log)
      alert(_("Could not save the local gallery or dictionary.")) unless @profile_error_announced
      @profile_error_announced = true
    end

    def action(selection, replay, viewer)
      if selection["kind"] == "command" && selection["action"] == "krowa_definition" &&
          replay.state[:surrender_words].keys.any? { |name| name.to_s.casecmp(viewer).zero? }
        word = @private_reveal.word || replay.state[:solution]
        word ? definition_dialog(word) : alert(_("Waiting for the private solution."))
        return true
      end
      case @game.local_action(selection, replay, viewer)
      when :definition then definition_dialog(selection["word"]); true
      when :gallery then open_gallery(replay: replay); true
      when :gallery_unavailable then gallery_unavailable; true
      else false
      end
    end

    def error(status)
      @audio.play(@game.error_sound(status))
    end

    def word_proposals
      @word_proposals ||= KrowaWordProposals.new(@program, user: Session.name)
    end

    def local_shortcuts; word_proposals.shortcuts; end

    def handle_local_shortcut(shortcut, surface:)
      return false unless shortcut.action_kind == 'krowa_word_proposal'
      word_proposals.submit(shortcut.action_name, surface: surface)
      true
    end

    def action_rejected(selection, status)
      word_proposals.rejected(selection, status)
    end

    def automatic_error(status)
      return if @last_automatic_error == status
      @last_automatic_error = status
      alert(@game.move_error(status))
    end

    def event(event, before, after, viewer, repository, &announce)
      @game.event_sounds(event, before, after, viewer, repository).each { |asset| @audio.play(asset) }
      if announce && @game.tower_solved_event?(event, before, after)
        tower_definition_announcement(after.state.fetch(:last_solution), &announce)
      end
    end

    def after_events(replay, viewer, context:)
      show_word_tower_notice(replay, viewer)
      record_daily_completion(replay, viewer)
      begin
        word = if replay.state[:options]["variant"] == "race"
          @private_reveal.update(replay, viewer, context) do |work|
            EltenAPI::Tasks.run(title: _("Receiving the private solution"), cancellable: true, show_after: 2) { work.call }
          end
        end
        identity = [replay.state[:commitment], word]
        if word && !@shown_words[identity]
          @shown_words[identity] = true
          speak(_("Solution: %{word}.") % {word: word}, stop: false, break_sequence: false)
        end
      rescue StandardError => error
        Log.warning("Krowa private solution delivery: #{error.class}") if defined?(Log)
      end
      # Publish the verified reveal before any modal dialog can pause the host.
      # Otherwise observers wait until the host closes their definition window.
      return unless replay.finished?
      word = replay.state[:last_solution]
      return if !word || @shown_words[word]
      @shown_words[word] = true
      definition_dialog(word)
      offer_result_publication(replay, viewer, word)
    end

    def close; @audio.close; end

    def game_saved(replay, viewer)
      return unless replay.state[:options]["variant"] == "tower_solo"

      offer_tower_publication(replay, viewer, finished: false)
    end

    private

    def show_word_tower_notice(replay, viewer)
      return if @tower_notice_checked || !@profile || replay.state[:phase] != :active
      return unless GameRoomParticipants.includes?(replay.players, viewer)
      valid = @tower_notice_valid
      return unless valid&.call

      @tower_notice_checked = true
      return if @profile.word_tower_notice_read?

      title = _("New Krowa variant")
      text = GameRoomUI::HelpText.new(title, text: word_tower_notice,
        type: EditBox::Flags::ReadOnly | EditBox::Flags::MultiLine, quiet: true)
      close = Button.new(_("Close"))
      form = GameRoomUI::Form.new([text, close], program: @program, quiet: true)
      form.close_unless(&valid)
      form.accept_button = form.cancel_button = close
      closed = false
      close.on(:press) do
        closed = true
        form.resume
      end
      form.wait
      @profile.mark_word_tower_notice_read if closed && valid.call
    rescue IOError, SystemCallError => error
      Log.warning("Krowa Word Tower notice: #{error.class}") if defined?(Log)
    end

    def word_tower_notice
      _("A new variant is available. You can now play Word Tower on your own. The attempt limits have been rebalanced for each word length and are the same in solo and team play. The solo leaderboard has a few surprises that make this variant more dynamic. For details, open Krowa's help during a game.\nThank you to Peterman for carefully adjusting the attempt limits and coming up with the whole idea for Solo Word Tower. Have fun!")
    end

    def gallery_unavailable
      alert(_("The gallery is available before the game starts and after it ends."))
    end

    def gallery_dialog
      entries = @profile.data["gallery"]
      mode = :latest
      words = []
      list = ListBox.new([], header: _("Krowa gallery"), quiet: true, empty_label: _("No guessed words"))
      sort = lambda do
        selected = words[list.index]
        words = entries.keys.sort_by do |word|
          case mode
          when :attempts then [entries[word]["attempts"], word]
          when :length then [word.length, word]
          else [-entries[word]["at"], word]
          end
        end
        list.options = words.map do |word|
          _("%{word}: %{attempts}") % {
            word: word, attempts: @game.attempt_count_text(entries[word]["attempts"])
          }
        end
        list.index = words.index(selected) || 0
      end
      list.bind_context do |menu|
        {latest: _("Newest"), attempts: _("Number of attempts"), length: _("Number of letters")}.each do |key, label|
          menu.option(label) { mode = key; sort.call; list.focus }
        end
      end
      list.on(:select) { @leaderboards.show_word_ranking(words[list.index]) unless words.empty? }
      close = Button.new(_("Close"))
      attempts = KrowaAttemptListView.new(@game, selection: -> { words[list.index] }) do |word|
        entry = entries[word]
        entry && entry['words'] ? {word: word, words: entry['words']} : nil
      end
      form = GameRoomUI::Form.new([list, attempts.field, close], program: @program, quiet: true)
      form.cancel_button = close
      close.on(:press) { form.resume }
      sort.call
      form.wait
    end

    def settings_dialog
      values = @audio.settings
      music = CheckBox.new(_("Music"), checked: values["music"])
      music_volume = volume_list(_("Music volume"), values["music_volume"])
      effects = CheckBox.new(_("Sound effects"), checked: values["effects"])
      effects_volume = volume_list(_("Sound effects volume"), values["effects_volume"])
      dictionary = Button.new(_("My dictionary"))
      save, cancel = Button.new(_("Save")), Button.new(_("Cancel"))
      form = GameRoomUI::Form.new([music, music_volume, effects, effects_volume, dictionary, save, cancel],
        program: @program, quiet: true)
      form.accept_button, form.cancel_button = save, cancel
      saved = false
      dictionary.on(:press) do
        dictionary_dialog
        dictionary.focus
      end
      save.on(:press) do
        @audio.save("music" => music.checked, "effects" => effects.checked,
          "music_volume" => 100 - music_volume.index, "effects_volume" => 100 - effects_volume.index)
        saved = true
        form.resume
      rescue IOError, SystemCallError
        alert(_("Local settings could not be saved."))
      end
      cancel.on(:press) { form.resume }
      form.wait
      saved
    end

    def dictionary_dialog
      loop do
        words = @profile.data["dictionary"].to_a.sort
        if words.empty?
          alert(_("Your dictionary is empty."))
          return
        end

        selected = nil
        list = ListBox.new(words, header: _("My dictionary - select words to remove with Space"),
          quiet: true, flags: ListBox::Flags::MultiSelection)
        remove = Button.new(_("Remove selected"))
        close = Button.new(_("Close"))
        form = GameRoomUI::Form.new([list, remove, close], program: @program, quiet: true)
        form.cancel_button = close
        remove.on(:press) do
          selected = list.multiselections.filter_map { |index| words[index] }
          form.resume
        end
        close.on(:press) { form.resume }
        form.wait
        return if selected == nil
        if selected.empty?
          alert(_("Select at least one word."))
          next
        end
        next unless confirm(_("Remove the selected words from your dictionary?"))

        @profile.remove_dictionary(selected)
        alert(_("Removed words: %{words}.") % {words: selected.join(", ")})
      end
    rescue StandardError => error
      Log.warning("Krowa dictionary removal: #{error.class}: #{error.message}") if defined?(Log)
      alert(_("Could not save changes to your dictionary."))
    end

    def volume_list(title, value)
      ListBox.new(100.downto(0).map { |number| "#{number}%" }, header: title, index: 100 - value, quiet: true)
    end

    def definition_dialog(word)
      display_definition = definition_text do
        EltenAPI::Tasks.run(title: _("Word definition"), cancellable: true, show_after: 2) { @definitions.definition_for(word) }
      end
      display_word = utf8_text(word)
      text = EditBox.new(_("Solution"), type: EditBox::Flags::ReadOnly | EditBox::Flags::MultiLine,
        text: _("%{word}\r\n\r\n%{definition}\r\n\r\nSource: https://sjp.pl/") % {
          word: display_word, definition: display_definition
        }, quiet: true)
      close = Button.new(_("Close"))
      form = GameRoomUI::Form.new([text, close], program: @program, quiet: true)
      form.accept_button = close
      form.cancel_button = close
      close.on(:press) { form.resume }
      form.wait
    end

    def tower_definition_announcement(word, &announce)
      task = begin
        EltenAPI::Tasks.start(timeout: 8) { @definitions.definition_for(word) }
      rescue EltenAPI::Tasks::Busy
        nil
      end
      DefinitionAnnouncement.new(task) do |outcome|
        announce.call(definition_text do
          raise IOError unless outcome
          raise outcome.error if outcome.error

          outcome.value
        end)
      end
    end

    def definition_text
      utf8_text(yield || _("No definition was retrieved."))
    rescue GameRoomKrowa::DefinitionNotFoundError
      _("No definition in SJP.")
    rescue StandardError
      _("Could not retrieve the definition from SJP.")
    end

    def utf8_text(value)
      text = value.to_s.dup
      text.force_encoding(Encoding::UTF_8) if text.encoding == Encoding::BINARY
      text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: "�").scrub
    end

    def record_daily_completion(replay, viewer)
      state = replay.state
      return unless state[:options]["variant"] == "daily"
      own = state[:results].find { |name, _result| @game.send(:same_user?, name, viewer) }
      return if own == nil || state[:day].to_s.empty? || @daily_recorded[state[:day]]

      result = EltenAPI::Tasks.run(title: _("Saving Daily Krowa"), cancellable: false, show_after: 2) do
        @server_store.record_daily_completion(state[:day], solved: own.last[:solved] == true)
      end
      if result
        @daily_recorded[state[:day]] = true
      else
        @daily_recorded[state[:day]] = :failed
        alert(_("Could not save Daily Krowa completion on the server. The program will try again when the game is reopened."))
      end
    rescue StandardError => error
      @daily_recorded[state[:day]] = :failed if state && state[:day]
      Log.warning("Krowa daily completion: #{error.class}: #{error.message}") if defined?(Log)
      alert(_("Could not save Daily Krowa completion on the server. The program will try again when the game is reopened."))
    end

    def offer_result_publication(replay, viewer, word)
      state = replay.state
      variant = state[:options]["variant"]
      if %w[random daily].include?(variant) && replay.players.length == 1
        player, result = state[:results].find { |name, _value| @game.send(:same_user?, name, viewer) }
        return unless player && result[:solved]
        key = "#{variant}:#{state[:day]}:#{word}:#{result[:attempts]}:#{state[:started_ms]}"
        return if @publication_offered[key]
        @publication_offered[key] = true
        count = @game.attempt_count_text(result[:attempts])
        title = variant == 'daily' ?
          _("Publish your Daily Krowa result: %{attempts}?") % {attempts: count} :
          _("Publish the result for %{word}: %{attempts}?") % {word: word, attempts: count}
        return publish_with_choice(title) do |include_attempts|
          words = include_attempts ? KrowaAttemptHistory.rounds(replay).fetch(state[:round], []) : nil
          if variant == "daily"
            @leaderboards.publish_daily(state[:day], result[:attempts], words: words)
          else
            @leaderboards.publish_word(word, result[:attempts], words: words)
          end
        end
      end

      return unless @game.tower?(state) && replay.finished?

      offer_tower_publication(replay, viewer, finished: true)
    end

    def offer_tower_publication(replay, viewer, finished:)
      return unless @game.send(:same_user?, replay.players.first, viewer)
      return unless @server_store&.available?
      run_id = KrowaTowerScore.run_id(replay)
      return unless run_id
      return if finished && @publication_offered[run_id]

      valid = GameRoomUI.login_scope(@program, user: viewer)
      completed = replay.state[:completed].length
      return if completed.zero?
      if replay.state[:options]["variant"] != "tower_solo"
        return offer_finished_team_tower(replay, run_id, valid) if finished
        return
      end

      policy = nil
      can_offer = tower_publication_task(valid) do
        policy = tower_publication(valid)
        choice = policy.choice(run_id)
        [choice, choice.nil? && completed > @server_store.best_tower_score(:solo)]
      end
      return unless can_offer && valid.call
      choice, prompt = can_offer
      if prompt
        title = if finished
          tower_result_title(completed)
        else
          _("Do you want to publish the progress of this game on the leaderboard? Publishing also shares future saves and the final result. Choosing Do not publish disables publication for this game.")
        end
        choice = publication_choice(title, decline: :declined, valid: valid)
        return unless choice && valid.call
        choice = tower_publication_task(valid) do
          if choice == :with_attempts && !@server_store.attempt_histories_available?
            :history_unavailable
          else
            policy.remember(run_id, choice)
          end
        end
      end
      return unless choice && valid.call
      if choice == :history_unavailable
        alert(_("Attempt lists are not enabled on the server yet. You can publish the result without the list."))
        return
      end
      @publication_offered[run_id] = true if finished
      return if choice == :declined

      loop do
        published = publish_tower_result(replay, run_id, finished: finished, include_attempts: choice == :with_attempts, valid: valid)
        break if published || !valid.call || !confirm(_("Try publishing the Word Tower score again?")) || !valid.call
      end
    end

    def offer_finished_team_tower(replay, run_id, valid)
      completed = replay.state[:completed].length
      personal_best = tower_publication_task(valid) { completed > @server_store.best_tower_score(:team) }
      return unless personal_best && valid.call

      @publication_offered[run_id] = true
      publish_with_choice(tower_result_title(completed), valid: valid) do |include_attempts|
        publish_tower_result(replay, run_id, finished: true, include_attempts: include_attempts, valid: valid)
      end
    end

    def tower_result_title(completed)
      _("Publish your Word Tower result? Completed rounds: %{rounds}.") % {rounds: completed}
    end

    def publish_tower_result(replay, run_id, finished:, include_attempts:, valid:)
      histories = include_attempts ? KrowaAttemptHistory.rounds(replay) : {}
      rounds = tower_publication_rounds(replay.state, histories: histories, finished: finished)
      @leaderboards.publish_tower(run_code: KrowaTowerScore.code(run_id, finished: finished),
        participants: replay.players, rounds: rounds, finished: finished, valid: valid)
    end

    def tower_publication(valid)
      resources = EltenLink::Apps.private_resources(EltenLink::Client.new, @program.server_app_uuid)
      KrowaTowerPublication.new(resources, valid: valid)
    end

    def tower_publication_task(valid)
      result = EltenAPI::Tasks.run(title: _("Checking Word Tower publication"), cancellable: true, show_after: 2) do
        yield if valid.call
      end
      result if valid.call
    rescue EltenAPI::Tasks::Cancelled
      nil
    rescue StandardError => error
      raise unless error.is_a?(IOError) || error.is_a?(SystemCallError) || GameRoomNetworkErrors.expected?(error)
      alert(_("Could not check or save the Word Tower publication choice.")) if valid.call
      nil
    end

    def publish_with_choice(title, **dialog_options)
      valid = dialog_options[:valid]
      initial = :with_attempts
      loop do
        choice = publication_choice(title, initial, **dialog_options)
        return if choice == nil || (valid && !valid.call)
        # A failed upload returns to the choices. Retrying is another explicit
        # user decision, never an automatic repetition of a network write.
        result = yield(choice == :with_attempts)
        return if result == true
        next if initial == :history_conflict
        initial = result == :history_conflict ? :history_conflict : choice
      end
    end

    def publication_choice(title, initial = :with_attempts, decline: nil, valid: nil)
      selected = nil
      choices = [:with_attempts, :without_attempts, decline]
      labels = [_("Publish"), _("Publish without attempt list"), _("Do not publish")]
      if initial == :history_conflict
        choices.shift
        labels.shift
      end
      list = ListBox.new(labels, header: title, index: choices.index(initial) || 0,
        flags: ListBox::Flags::LeftRight, quiet: true)
      accept, cancel = Button.new(_("Choose")), Button.new(_("Cancel"))
      form = GameRoomUI::Form.new([list, accept, cancel], program: @program, quiet: true)
      form.close_unless(&valid) if valid
      form.accept_button, form.cancel_button = accept, cancel
      form.hide(accept)
      form.hide(cancel)
      accept.on(:press) { selected = choices[list.index]; form.resume }
      cancel.on(:press) { form.resume }
      form.wait
      selected
    end

    def tower_publication_rounds(state, histories: {}, finished: true)
      rounds = state[:completed].each_with_index.map do |round, index|
        {word: round[:word], attempts: round[:attempts], solved: true, words: histories[index + 1]}
      end
      if finished && state[:last_solution]
        rounds << {word: state[:last_solution], attempts: state[:attempts].length, solved: false,
          words: histories[state[:round]]}
      end
      rounds
    end

  end
end
