# encoding: UTF-8
require_relative 'practice'
require_relative 'word_bank'
require_relative 'text_library'
require_relative 'braille'
require_relative 'settings'
require_relative 'error_feedback'
require_relative 'text_import_dialog'
require_relative 'text_library_dialog'
require_relative 'survival_music'
require_relative 'survival_rankings'
require_relative 'shared_text'
require_relative 'spectator_feedback'
require_relative '../game_sounds'
require_relative '../game_room_ui'
require_relative '../hidden_submissions'
require_relative '../realtime/progress'
require 'securerandom'

module GameRoomTyping
  using GameRoomLocalization::Translations
  class Client
    using GameRoomLocalization::Translations

    def initialize(program, game, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }, checkpoint_vault: nil,
      progress_factory: nil, transport: nil, server_tables: nil, ranking_store: nil, spectator_channel_factory: nil, **_services)
      @program, @game, @clock = program, game, clock
      @transport = transport
      @server_tables, @ranking_store = server_tables, ranking_store
      @ui_thread = Thread.current
      @progress_factory = progress_factory || ->(**options, &block) { GameRoomRealtime::Progress.new(**options, &block) }
      @library = TextLibrary.new(program)
      @settings = Settings.new(program)
      @feedback = ErrorFeedback.new(program, @settings, speech: ->(text) { announce(text, stop: !@input_echo) })
      @spectator_channel_factory = spectator_channel_factory
      @round = nil
      @checkpoint_vault = checkpoint_vault
    end

    def _(source); GameRoomContent.utf8(super(source)); end

    def bind_screen(session_id:, table_id:, owner:, viewer:, members:)
      @viewer = viewer
      @session_id = session_id
      @table_id = table_id
      @spectator = SpectatorFeedback.new(program: @program, table_id: table_id, session_id: session_id,
        owner: owner, viewer: viewer, members: members, clock: @clock, channel_factory: @spectator_channel_factory)
    end

    def start
      return false if @closed
      @progress ||= @progress_factory.call(program: @program, clock: @clock,
        key: [:mania_pisania, @table_id, @session_id, @viewer]) { |background| frame(background: background) }
      true
    end
    def background_progress?; true; end
    def update_table_control(session)
      @restored_through = session['__event_id_base'].to_i
      @spectator&.update_control(session)
    end
    def refresh_due?; @ranking_waiting == true && !covered?; end
    def action(_selection, _replay, _viewer); false; end
    def error(_status); end

    # GameScreen calls this for every durable event. It presents the canonical
    # history itself; local practice is synchronized in before_wait/after_events,
    # not here, so network events cannot reset a word or repeat its prompt.
    def event(_event, _before_replay, _after_replay, _viewer, _repository); end

    def automatic_error(status)
      if @save_action || @replay&.state&.[](:saving)
        @save_action = nil
        @save_requested = false
        @checkpoint_error = true
        @practice&.resume unless @replay&.state&.[](:saving)
        alert(@game.move_error(status))
        return
      end
      @shared_text_parts = nil if @replay&.state&.[](:phase) == :setup
      @result_error = true
      alert(@game.move_error(status))
    end

    def context_data
      return {'typing_save_action' => @save_action} if @save_action
      if @replay&.state&.[](:saving) && @practice&.paused? && @replay.players.length > 1 && !@result_confirmed && !@checkpoint_error
        return checkpoint_context(@replay.state[:saving])
      end
      if @shared_text_parts && shared_text_pending?(@replay)
        state = @replay.state
        part = @shared_text_parts[SharedText.next_index(state[:text_transfer], @shared_text_parts.first)]
        return {'typing_text_part' => {'session_id' => @session_id, 'owner' => state[:owner], 'round' => state[:round], 'part' => part}} if part
      end
      return {'typing_result' => @blocked_result} if @blocked_result && !@result_confirmed && !@result_error
      return {} unless @practice&.result && !@result_error && !@result_confirmed
      {'typing_result' => {'round' => @round, 'result' => @practice.result.dup}}
    rescue ArgumentError => exception
      @checkpoint_error = true
      alert(_('Could not prepare the typing save: %{reason}') % {reason: GameRoomContent.utf8(exception.message)})
      {}
    end

    def before_wait(replay, viewer)
      @viewer ||= viewer
      @replay = replay
      @spectator&.update(replay)
      saving = replay.state[:saving]
      if saving && archived_event?(saving[:event_id]) && @viewer.to_s.casecmp?(replay.state[:owner].to_s)
        if @restore_resume_requested != saving[:id]
          @restore_resume_requested = saving[:id]
          queue_save_action('save_resume', saving[:id])
        end
      else
        @restore_resume_requested = nil
      end
      if shared_text_pending?(replay)
        prepare_shared_text(replay)
        return
      end
      @shared_text_prepared = nil
      @shared_text_parts = nil
      @shared_text_preparation_error = nil
      @deferred_shared_text = false
      @shared_limits_retry_at = nil
      @result_confirmed = replay.state[:results].keys.any? { |name| name.casecmp?(viewer) }
      synchronize_save_pause
      return unless replay.state[:phase] == :active && !@result_confirmed && replay.players.any? { |name| name.casecmp?(viewer) }
      return if @round == replay.state[:round]

      # Picking/pasting a private text belongs to the visible game, never to
      # the active UI bridge while the player is reading Messages or the forum.
      options = replay.state[:options]
      unless @word_bank&.language == options.fetch('word_language', 'pl')
        @word_bank = WordBank.for_options(options)
      end
      return if covered? && options['variant'] == 'free' && %w[local pasted].include?(options['text']) &&
        !replay.state[:shared_text] && !archived_event?(replay.round_timing&.first)

      start_round(replay, viewer, options)
    rescue TextSelection::Unavailable
      block_round
      alert(_('The selected text is no longer available on this computer. Choose it again in the table settings before starting.'))
    rescue BrailleUnavailable, Fiddle::DLError => exception
      block_braille_round(exception)
    rescue IOError => exception
      block_music_round(exception)
    end

    private def start_round(replay, viewer, options)
      save_progress
      @music&.close
      @music = nil
      @reset_progress_round = nil
      @blocked_result = nil
      @practice = nil
      text_id = "builtin:#{options['text']}"
      shared = replay.state[:shared_text]
      restoring = archived_event?(replay.round_timing&.first) && !@restored_round_loaded
      @restored_private_data = nil unless restoring
      restored = restored_checkpoint(replay, viewer) if restoring
      private_source = @restored_private_data && @restored_private_data['source']
      private_source = private_source.merge('id' => @restored_private_data['text_id']) if private_source
      shared ||= private_source
      @shared_text_parts = nil if shared
      document = nil
      selected = TextSelection.resolve(options, @library) { |verified| document = verified } if !shared && TextSelection.descriptor(options)
      if selected
        shared = selected
      elsif !shared && options['variant'] == 'free' && TextSelection.descriptor(options)
        raise TextSelection::Unavailable
      else
        # Compatibility with tables created before text selection moved to
        # table creation. Newly prepared tables never reopen a source picker.
        text_id = choose_text if !shared && options['variant'] == 'free' && options['text'] == 'local'
        text_id = TextImportDialog.new(@program, @library, paste_only: true).wait if !shared && options['variant'] == 'free' && options['text'] == 'pasted'
      end
      text_id = shared['id'] if shared
      text = shared || @library.fetch(text_id)
      if options['variant'] == 'free' && options['text'] != 'own' && !text
        # Cancelling local selection leaves a real, explicit empty result.
        text_id = 'builtin:apple_tree'
        text = @library.fetch(text_id)
        cancelled = true
      end
      @translator ||= LibLouis.discover(program: @program) if options['input'] != 'keyboard'
      progress = replay.players.length == 1 ? @library.progress_for(text_id).slice('position') : {}
      if text && options['variant'] == 'free'
        document ||= Document.new(text.fetch('text'))
        progress = {} if progress['position'].to_i >= document.tokens.length
      end
      @round = replay.state[:round]
      @focus_round = @round
      @result_error = @result_confirmed = false
      if options['variant'] == 'survival'
        @music = SurvivalMusic.new(@program, difficulty: options.fetch('difficulty', 'easy'), settings: @settings)
      end
      @practice = Practice.new(options: options, word_bank: @word_bank, seed: replay.state[:seed],
        multiplayer: replay.players.length > 1, text: document, text_id: text_id,
        progress: progress, translator: @translator, table: restored && restored['table'] != 'custom' ? restored['table'] : @settings['braille_table'], clock: @clock,
        recording_seconds: @music&.duration)
      @source_item = text && {'title' => text['title'], 'text' => text['text']}
      if restored
        @practice.restore(restored, written_text: @restored_private_data&.[]('written_text'), paused: !!replay.state[:saving])
      else
        @practice.start
      end
      @restored_round_loaded = true if restoring
      @practice.finish if cancelled
      synchronize_save_pause
    end

    def after_events(replay, viewer, context:)
      before_wait(replay, viewer)
      save_progress if @practice&.finished?
      offer_survival_record(replay, viewer)
    end

    def attach_view(form, surface)
      detach_view
      return unless surface.is_a?(GameSurfaces::TypingSurface)
      @ui_thread = Thread.current
      @form, @surface = form, surface
      surface.on_character = method(:input)
      surface.on_command = method(:command)
      start unless @progress
      @progress.attach(form)
      present unless covered?
    end

    def detach_view
      @progress&.detach
      if @surface
        @surface.on_character = nil
        @surface.on_command = nil
      end
      @form = @surface = nil
    end

    def tick
      @progress ? @progress.update : frame
    end

    def frame(background: false)
      return if @presenting || @closed
      @background_frame = background
      @spectator&.tick { |kind, value| present_spectator_feedback(kind, value) }
      update_spectator_music
      if @shared_limits_retry_at && @clock.call >= @shared_limits_retry_at && shared_text_pending?(@replay)
        prepare_shared_text(@replay)
      end
      if @deferred_shared_text && !background && !covered? && shared_text_pending?(@replay)
        prepare_shared_text(@replay)
      end
      if @shared_text_preparation_error && !background && !covered?
        message, @shared_text_preparation_error = @shared_text_preparation_error, nil
        alert(message)
      end
      return unless @practice
      complete_prompt unless speech_pending?
      @practice.tick
      present(background: background)
    rescue BrailleUnavailable, Fiddle::DLError => exception
      block_braille_round(exception)
    rescue IOError => exception
      block_music_round(exception)
    ensure
      @background_frame = false
    end

    def input(character)
      return if !@practice || @practice.paused? || @practice.finished? || @result_confirmed || @presenting
      return if @practice.braille? && !SixKeyChord.input?(character)
      @input_echo = echo_input(character)
      complete_prompt # A fresh key intentionally interrupts the word prompt.
      @practice.input(character)
      present
    rescue BrailleUnavailable, Fiddle::DLError => exception
      # A custom table can reject a later word. Retire this practice result,
      # not the entire native UI loop.
      block_braille_round(exception)
    rescue IOError => exception
      block_music_round(exception)
    ensure
      @input_echo = false
    end

    def command(command)
      if (seat = /\Atyping_watch_([1-8])\z/.match(command))
        player = @spectator&.observe_player(seat[1].to_i - 1)
        if player
          @spectator_music&.stop
          announce(_('Perspective: %{player}.') % {player: GameRoomContent.utf8(player)})
          repeat_observed_prompt(stop: false)
          soundtrack = @spectator.current_music
          start_spectator_music(*soundtrack) if soundtrack
        end
        return
      end
      if @spectator&.observing?
        return repeat_observed_prompt if command == 'typing_repeat'
        return @spectator.request_help(command)
      end
      return unless @practice && !@practice.paused?
      case command
      when 'typing_spell' then present_help { @practice.spell }
      when 'typing_repeat' then present_help { @practice.repeat }
      when 'typing_word_rest' then present_help { @practice.remaining_word }
      when 'typing_sentence' then present_help { @practice.remaining_sentence }
      when 'typing_status'
        speak(typing_progress_text)
      when 'typing_finish'
        @practice.finish
        save_progress
        present
      end
    rescue BrailleUnavailable, Fiddle::DLError => exception
      block_braille_round(exception)
    end

    def pending_screen_action(replay)
      if !@save_dialog_running && requested_save_ready?(replay)
        @save_dialog_running = true
        :save_game
      end
    end

    private def requested_save_ready?(replay)
      @save_requested && @save_requested == replay.state.dig(:saving, :id) &&
        @viewer.to_s.casecmp?(replay.state[:owner].to_s) && @game.save_ready?(replay)
    end

    def prepare_save(replay, context:)
      return true if replay.state[:phase] == :between
      unless replay.state[:phase] == :active
        alert(_('Start typing before saving the game.'))
        return false
      end
      return true if requested_save_ready?(replay)
      return false if @save_requested || replay.state[:saving]
      return false unless @viewer.to_s.casecmp?(replay.state[:owner].to_s)
      if replay.players.length == 1 && !@viewer.to_s.casecmp?(replay.players.first)
        alert(_('Only the solo player can save their private typing progress.'))
        return false
      end
      options = replay.state[:options]
      if replay.players.length == 1 && options['variant'] == 'free' && %w[local pasted].include?(options['text']) && @source_item
        return false unless confirm(_('Save this solo game on your Elten account? The text "%{title}" will be included in a private archive.') % {title: @source_item['title']})
      end
      @practice&.pause
      @music&.stop
      if replay.players.length == 1
        raise ArgumentError, _('Typing has not started.') unless @practice
        @checkpoint_vault ||= context.hidden_submissions
        payload = {'format' => 1, 'checkpoint' => @practice.snapshot, 'source' => @source_item, 'text_id' => @practice.text_id}
        if (written = @practice.completed_writing)
          raise ArgumentError, _('The typing checkpoint is too large or invalid.') unless TextLibrary.valid_written_text?(written)
          payload['written_text'] = written
        end
        @checkpoint_vault.prepare(session_id: context.session_id, round_id: "mania-save:#{replay.state[:round]}",
          user: @viewer, payload: payload)
      end
      @save_requested = SecureRandom.hex(16)
      @checkpoint_error = false
      queue_save_action('save_begin', @save_requested)
      false
    rescue ArgumentError, HiddenSubmissions::StorageError => exception
      @practice&.resume
      alert(_('Could not prepare the typing save: %{reason}') % {reason: GameRoomContent.utf8(exception.message)})
      false
    end

    def save_finished(success)
      @save_dialog_running = false
      return if success
      requested = @save_requested
      @save_requested = false
      saving = @replay&.state&.[](:saving)
      queue_save_action('save_cancel', requested) if requested && saving && saving[:id] == requested &&
        @viewer.to_s.casecmp?(@replay.state[:owner].to_s)
    end

    def show_settings
      texts = Button.new(_('Local texts and progress'))
      labels = BrailleCatalog.labels
      tables = BrailleCatalog::FILES.keys.select { |id| BrailleCatalog.visible?(id) }.map { |id| [id, labels.fetch(id)] }
      current_table = @settings['braille_table']
      unless BrailleCatalog::FILES.key?(current_table)
        tables << [current_table, _('Local Liblouis table') + ': ' + File.basename(current_table)]
      end
      tables << [nil, _('Local Liblouis table')]
      table = ListBox.new(tables.map { |_id, label| GameRoomContent.utf8(label) }, header: _('Braille table'),
        index: tables.index { |id, _label| id == current_table } || 0, quiet: true)
      speech = CheckBox.new(_('Announce typing errors with speech'), checked: @settings['error_speech'])
      sounds = CheckBox.new(_('Announce typing errors with sounds'), checked: @settings['error_sounds'])
      # Native Elten settings use descending percentage lists: Up increases
      # the value, Down decreases it, one percent per item.
      volume = ListBox.new(100.downto(0).map { |number| "#{number}%" },
        header: _('Music volume'), index: 100 - @settings['music_volume'], quiet: true)
      echo = ListBox.new([_('Use Elten setting'), _('None'), _('Characters'), _('Words'), _('Characters and words')],
        header: _('Typing echo during the game'), index: Settings::ECHO_MODES.index(@settings['typing_echo']), quiet: true)
      save, cancel = Button.new(_('Save')), Button.new(_('Cancel'))
      form = GameRoomUI::Form.new([table, speech, sounds, volume, echo, texts, save, cancel], program: @program, quiet: true)
      form.accept_button, form.cancel_button = save, cancel
      saved = false
      texts.on(:press) { choose_text(select: false); texts.focus }
      save.on(:press) do
        translator = nil
        begin
          value = tables.fetch(table.index).first || choose_local_braille_table
          unless value
            form.index = 0
            table.focus
            next
          end
          table_changed = value != @settings['braille_table']
          if table_changed
            translator = LibLouis.discover(program: @program)
            translator.table_path(value)
          end
          @settings.save('braille_table' => value, 'error_speech' => speech.checked, 'error_sounds' => sounds.checked,
            'music_volume' => 100 - volume.index, 'typing_echo' => Settings::ECHO_MODES.fetch(echo.index))
          @practice&.select_braille_table(value) if table_changed
          @music&.update_volume
          saved = true
          form.resume
        rescue BrailleUnavailable, Fiddle::DLError => exception
          alert(_('Braille is unavailable: %{reason}') % {reason: GameRoomContent.utf8(exception.message)})
        rescue IOError, SystemCallError
          alert(_('Could not save typing settings.'))
        ensure
          translator&.close
        end
      end
      cancel.on(:press) { form.resume }
      form.wait
      saved
    end

    def close
      @closed = true
      @progress&.close
      @progress = nil
      @spectator&.close
      @spectator_music&.close
      @spectator_music = nil
      detach_view
      @music&.close
      @music = nil
      @translator&.close
      @translator = nil
      save_progress
    end

    private

    def offer_survival_record(replay, viewer)
      return if @closed || @ranking_done || !replay.finished?
      if covered?
        @ranking_waiting = true
        return
      end
      @ranking_waiting = false
      candidate = SurvivalRankings.candidate(replay, viewer)
      return @ranking_done = true unless candidate
      @ranking_store ||= SurvivalRankings::Store.new(@program, server_tables: @server_tables) if @server_tables
      return unless @ranking_store&.available_to?(viewer)
      difficulty, words = candidate
      offers = SurvivalRankings.pending_offers(viewer)
      unless offers[difficulty] == words
        @ranking_done = true
        improved = EltenAPI::Tasks.run(title: _('Checking your Survival record'), cancellable: true, show_after: 2) do |_progress, token|
          @ranking_store.record(difficulty, words, token: token)
        end
        return unless improved && @ranking_store.available_to?(viewer)
        offers[difficulty] = words
      end
      return if @closed
      if covered?
        @ranking_done = false
        @ranking_waiting = true
        return
      end
      @ranking_done = true
      offers.delete(difficulty)
      message = n_('You typed %{count} correct word. Publish your new Survival record?',
        'You typed %{count} correct words. Publish your new Survival record?', words) % {count: words}
      publish_survival_record(difficulty, words) if confirm(message) && !@closed && @ranking_store.available_to?(viewer)
    rescue EltenAPI::Tasks::Cancelled
      nil
    rescue SurvivalRankings::Unavailable, EltenLink::Error => error
      Log.warning("Survival personal record: #{error.class}") if defined?(Log)
    end

    def publish_survival_record(difficulty, words)
      result = EltenAPI::Tasks.run(title: _('Publishing result'), cancellable: true, show_after: 2) do |_progress, token|
        @ranking_store.publish(difficulty, words, token: token)
      end
      alert(_('Result published.')) if result == :published
    rescue EltenAPI::Tasks::Cancelled
      nil
    rescue SurvivalRankings::Unavailable, EltenLink::Error => error
      Log.warning("Survival record publication: #{error.class}") if defined?(Log)
      alert(_('Could not publish the result.'))
    end

    def queue_save_action(action, save_id)
      @save_action = {'action' => action, 'save_id' => save_id,
        'round' => @replay.state[:round], 'owner' => @viewer}
    end

    def covered?
      @background_frame || GameRoomBackgroundPolicy.covered?(@ui_thread, program: @program, form: @form)
    end

    def announce(text, stop: true)
      background = covered?
      return false unless GameRoomBackgroundPolicy.speech?(@program, covered: background)
      background ? speak(text, stop: false, break_sequence: false) : speak(text, stop: stop)
      true
    end

    def echo_input(character)
      mode = @settings.typing_echo
      text = echo_text_for(character, mode)
      if @spectator&.publishing?
        word = character == ' '
        same_echo = mode == 'characters_and_words' || mode == (word ? 'words' : 'characters')
        combined = same_echo ? text : echo_text_for(character, 'characters_and_words')
        @spectator.record(word ? 'word' : 'character', combined) unless combined.to_s.empty?
        if !word && @practice.braille?
          dots = mode == 'words' ? text : spectator_dots(character)
          @spectator.record('dots', dots) unless dots.to_s.empty?
        end
      end
      return false if text.to_s.empty?
      # Speak now, before input can generate a new word prompt. Queue behind
      # an outstanding prompt, without blocking typing or the active UI clock.
      announce(GameRoomContent.utf8(text), stop: !prompt_speech_pending?)
    end

    def echo_text_for(character, mode)
      text = if character == ' '
        @practice.buffer if %w[words characters_and_words].include?(mode)
      elsif %w[characters characters_and_words].include?(mode)
        character == "\b" ? (@practice.buffer[-1] if @practice.free?) : character
      end
      if text.to_s.empty?
        # A rejected cell never enters the word stream's buffer. Even word-only
        # echo must identify its points at the failed key, before it is lost.
        @practice.undefined_braille_echo(character) if mode == 'words'
      else
        @practice.echo_text(text, character: character)
      end
    end

    def spectator_dots(character)
      @practice.undefined_braille_echo(character)
    rescue BrailleUnavailable
      nil
    end

    def repeat_observed_prompt(stop: true)
      text = @spectator&.current_prompt
      announce(text, stop: stop) if text
    end

    def typing_progress_text
      _('Words: %{words}. Errors: %{errors}. WPM: %{wpm}.') % {
        words: @practice.engine.correct_words, errors: @practice.errors, wpm: @practice.engine.wpm}
    end

    def answer_spectator_help(recipient, id, command)
      return if !@practice || @practice.paused? || @round != @replay.state[:round]
      text = case command
      when 'typing_spell' then @practice.spell(assisted: false)
      when 'typing_word_rest' then @practice.remaining_word
      when 'typing_sentence' then @practice.remaining_sentence(byte_limit: SpectatorFeedback::HELP_TEXT_BYTES)
      when 'typing_status' then typing_progress_text
      end
      @spectator.reply_help(recipient, id, text)
    rescue BrailleUnavailable, Fiddle::DLError
      # Spectator help must not interrupt the player's round.
      nil
    end

    def present_spectator_feedback(kind, value)
      case kind
      when 'prompt'
        @spectator_music&.stop
        announce(value, stop: false)
      when 'character'
        announce(value, stop: false) if %w[characters characters_and_words].include?(@settings.typing_echo)
      when 'word'
        announce(value, stop: false) if %w[words characters_and_words].include?(@settings.typing_echo)
      when 'dots'
        announce(value, stop: false) if @settings.typing_echo == 'words'
      when 'error'
        free = @replay.state[:options]['variant'] == 'free'
        message = free ? _('Incorrect word.') : _('Errors: %{count} of 5.') % {count: value}
        @spectator_errors ||= ErrorFeedback.new(@program, @settings, speech: ->(text) { announce(text, stop: false) })
        @spectator_errors.present(message, count: value, free: free)
      when 'finish'
        @spectator_music&.stop
        GameRoomSounds.play(@program, 'typing_endgame')
      when 'music'
        start_spectator_music(*value)
      when 'question'
        answer_spectator_help(*value)
      when 'help'
        announce(value)
      end
    end

    def start_spectator_music(rate, position)
      state = @replay.state
      return if state[:options]['variant'] != 'survival' || @spectator_music_failed == state[:round]
      @spectator_music ||= SurvivalMusic.new(@program, difficulty: state[:options]['difficulty'], settings: @settings)
      @spectator_music.start(rate: rate, position: position) if position < @spectator_music.duration
    rescue IOError => error
      @spectator_music&.close
      @spectator_music = nil
      @spectator_music_failed = state[:round]
      Log.warning("Typoholism spectator music: #{error.message}") if defined?(Log)
    end

    def update_spectator_music
      return unless @spectator_music
      @spectator_music.stop unless @spectator.listening?
      @spectator_music.update_volume
    end

    def prompt_speech_pending?
      @prompt_speech_deadline && @clock.call < @prompt_speech_deadline &&
        respond_to?(:speech_actived, true) && speech_actived
    end

    def speech_pending?
      @pending_prompt && @clock.call < @pending_prompt[:deadline] &&
        respond_to?(:speech_actived, true) && speech_actived
    end

    def complete_prompt
      pending, @pending_prompt = @pending_prompt, nil
      return unless pending && pending[:practice].equal?(@practice) && !@practice.paused? && !@practice.finished?
      if @music
        rate, position = @practice.engine.playback_rate, @practice.engine.playback_position
        @music.start(rate: rate, position: position)
        @spectator&.record('music', [rate, position])
      end
      @practice.prompt_finished
    end

    def checkpoint_vault
      @checkpoint_vault ||= HiddenSubmissions::Vault.new(HiddenSubmissions::ProgramStorage.new(@program))
    end

    def checkpoint_context(saving)
      player = @replay.players.find { |name| name.casecmp?(@viewer) }
      return {} unless player && !saving[:checkpoints].key?(player)
      scope = {'session_id' => @session_id, 'round' => @round, 'save_id' => saving[:id], 'actor' => player}
      unless @checkpoint_scope == scope
        limits = @transport&.game_action_limits(@table_id)
        return {} if @transport && !(limits && limits.key?('max_stack_entry_bytes') && limits.key?('max_stack_entries'))
        @checkpoint_delivery = Checkpoint.delivery(@practice.snapshot, game_id: @game.id, round: @round,
          save_id: saving[:id], packet: {session_id: @session_id, actor: player}, limits: limits)
        @checkpoint_scope = scope.freeze
      end
      first = @checkpoint_delivery.first
      index = first.key?('part') ? SharedText.next_index(saving.dig(:parts, player), first['part']) : 0
      piece = @checkpoint_delivery[index]
      piece ? {'typing_checkpoint' => @checkpoint_scope.merge(piece)} : {}
    end

    # A returning client may first see a round that began after the save.
    # The accepted start event, not the first snapshot we see, is the boundary.
    def archived_event?(event_id)
      event_id.to_i.between?(1, @restored_through.to_i)
    end

    def restored_checkpoint(replay, viewer)
      return nil unless replay.state[:phase] == :active
      if replay.players.length == 1
        @restored_private_data = checkpoint_vault.reveal(session_id: @session_id,
          round_id: "mania-save:#{replay.state[:round]}", user: viewer)&.payload
        raise ArgumentError, _('The restored private typing progress is unavailable.') unless @restored_private_data
        @restored_private_data['checkpoint']
      else
        [replay.state.dig(:saving, :checkpoints), replay.state[:resume_checkpoints]].compact.each do |saved|
          prior = saved.find { |name, _checkpoint| name.casecmp?(viewer) }
          return prior.last if prior
        end
        nil
      end
    end

    def synchronize_save_pause
      return unless @replay
      state = @replay.state
      saving = state[:saving]
      @checkpoint_scope = @checkpoint_delivery = nil unless saving
      owner = @viewer.to_s.casecmp?(state[:owner].to_s)
      if @save_action
        key = @save_action['save_id']
        pending = if @save_action['action'] == 'save_begin'
          !saving && state[:resume_id] != key
        else
          saving && saving[:id] == key
        end
        @save_action = nil unless pending && owner && state[:phase] == :active && @save_action['round'] == state[:round]
      end
      @save_requested = false unless owner && @save_requested &&
        (saving ? saving[:id] == @save_requested : @save_action&.[]('save_id') == @save_requested)
      @checkpoint_error = false unless saving
      return unless @practice
      if saving
        @practice.pause
        @music&.stop
      elsif !@save_action && @practice.paused?
        @practice.resume
      end
    end

    def shared_text_pending?(replay)
      state = replay.state
      state[:phase] == :setup && !state[:shared_text] && @viewer.to_s.casecmp?(state[:owner].to_s) &&
        SharedText.required?(state[:options], replay.players, owner: state[:owner], transfer: state[:text_transfer])
    end

    def prepare_shared_text(replay)
      state = replay.state
      options = state[:options]
      descriptor = TextSelection.descriptor(options)
      # Importing the selected book from this client's settings can resolve
      # an earlier failure. No disk reads or hashing on idle UI frames.
      source = @library.fetch(descriptor['text_id']) if descriptor
      identity = [state[:round], state[:owner], options['text'], descriptor, source&.object_id]
      return if @shared_text_prepared == identity
      return if @shared_limits_retry_at && @clock.call < @shared_limits_retry_at
      limits = @transport&.game_action_limits(@table_id) || {}
      unless limits.key?('max_stack_entry_bytes') && limits.key?('max_stack_entries')
        # An unpopulated membership cache is not a rejection of this text.
        # Recheck the local cache on the existing UI clock; no network poll.
        @shared_limits_retry_at = @clock.call + 0.5
        return
      end
      @shared_limits_retry_at = nil
      # An already selected text needs no dialog and can be staged before the
      # game form attaches. Only legacy tables can still require a picker.
      if !descriptor && covered?
        @deferred_shared_text = true
        return
      end
      @deferred_shared_text = false
      @shared_text_prepared = identity
      @shared_text_parts = nil
      @shared_text_preparation_error = nil
      item = if descriptor
        TextSelection.resolve(options, @library) || raise(TextSelection::Unavailable)
      else
        id = if options['text'] == 'pasted'
          TextImportDialog.new(@program, @library, paste_only: true).wait
        else
          choose_text
        end
        id && @library.fetch(id)
      end
      current = @replay.state
      if item && shared_text_pending?(@replay) && current.values_at(:round, :owner, :options) == state.values_at(:round, :owner, :options)
        packet = {session_id: @session_id, actor: replay.players.first}
        @shared_text_parts = SharedText.parts(item, game_id: @game.id, round: state[:round], packet: packet,
          limits: limits, normalized: !descriptor.nil?)
      end
    rescue ArgumentError => error
      @shared_text_preparation_error = if error.is_a?(TextSelection::Unavailable)
        _('The selected text is no longer available on this computer. Choose it again in the table settings before starting.')
      else
        GameRoomContent.utf8(error.message)
      end
    end

    def present_help
      @presenting = true
      @practice.help_started
      speak(GameRoomContent.utf8(yield.to_s))
      speech_wait
    ensure
      @practice.help_finished
      @presenting = false
    end

    def present(background: false)
      return unless @practice
      @presenting = true
      notices = @practice.take_notices
      @music&.stop if @practice.finished? || @practice.paused? || notices.any? { |kind, _text| kind == :prompt }
      error_spoken = false
      notices.each do |kind, text, count|
        if kind == :error
          @spectator&.record('error', count)
          @feedback.present(GameRoomContent.utf8(text), count: count, free: @practice.free?)
          error_spoken = @settings['error_speech']
        else
          # The next word must not cancel the just-announced mistake. Native
          # stop:false queues it behind that message without blocking per-key UI.
          announced = announce(GameRoomContent.utf8(text), stop: !(error_spoken || @input_echo || prompt_speech_pending?))
          error_spoken = false
        end
        if kind == :prompt
          @spectator&.record('prompt', text)
          # Observe speech completion on the existing active-UI clock. Never
          # enter speech_wait from a timer/background bridge or per-word input.
          @pending_prompt = {practice: @practice, deadline: @clock.call + 30.0}
          @prompt_speech_deadline = @pending_prompt[:deadline] if announced
          complete_prompt unless announced && speech_pending?
        end
      end
      @music&.update_volume
      if @practice.finished? && !@completed_practice.equal?(@practice)
        @completed_practice = @practice
        @spectator&.record('finish')
        @music&.close
        @music = nil
        GameRoomSounds.play(@program, 'typing_endgame')
      end
      @surface&.present(buffer: @practice.display_buffer, braille: @practice.braille?) unless background || covered?
      if @focus_round && !background && !covered? && @focus_round == @round && @surface&.spec&.enabled && @surface.spec.round == @round
        target = @surface.fields.first
        index = @form&.fields&.index(target)
        if index
          @form.index = index unless @form.index == index
          @focus_round = nil
        end
      end
    rescue IOError => exception
      block_music_round(exception)
    ensure
      @presenting = false
    end

    def save_progress
      return unless @practice&.free? && @practice.engine.respond_to?(:snapshot) && @replay && @replay.players.length == 1
      return if @reset_progress_round == [@round, @practice.text_id]
      snapshot = @practice.engine.snapshot
      identity = [@practice.text_id, snapshot]
      return if @last_progress == identity
      @library.save_progress(@practice.text_id, snapshot)
      @last_progress = identity
    rescue IOError, SystemCallError => exception
      unless @progress_error_shown
        @progress_error_shown = true
        alert(_('Could not save typing progress: %{reason}') % {reason: exception.message})
      end
    end

    def block_braille_round(exception)
      block_round
      alert(_('Braille is unavailable: %{reason}') % {reason: GameRoomContent.utf8(exception.message)})
    end

    def block_music_round(exception)
      block_round
      alert(_('Survival music is unavailable: %{reason}') % {reason: GameRoomContent.utf8(exception.message)})
    end

    def block_round
      @music&.close
      @music = nil
      @round = @replay.state[:round]
      @practice = nil
      @blocked_result = {'round' => @round, 'result' => {'words' => 0, 'errors' => 5, 'levels' => 0, 'elapsed_ms' => 0, 'wpm' => 0.0, 'assisted' => true}}
    end

    def choose_text(select: true)
      reset = lambda do |id|
        @reset_progress_round = [@round, id] if @practice&.text_id == id
        @last_progress = nil
      end
      TextLibraryDialog.new(@program, @library, on_reset: reset,
        alert: ->(text) { alert(text) }, confirm: ->(text) { confirm(text) }).wait(select: select)
    end

    def choose_local_braille_table
      label = _('Choose a Liblouis table: .ctb, .utb, .tbl or .uti.')
      alert(label)
      root = 'C:/Program Files/NVDA/louis/tables/'
      root = '' unless File.directory?(root)
      tree = FilesTree.new(label, path: root, extensions: LibLouis::TABLE_EXTENSIONS, quiet: true)
      accept, cancel = Button.new(_('Open')), Button.new(_('Cancel'))
      form = GameRoomUI::Form.new([tree, accept, cancel], program: @program, quiet: true)
      form.accept_button, form.cancel_button = accept, cancel
      chosen = nil
      accept.on(:press) do
        candidate = tree.selected.to_s
        if File.file?(candidate) && LibLouis::TABLE_EXTENSIONS.include?(File.extname(candidate).downcase)
          chosen = candidate
          form.resume
        else
          alert(label)
          form.index = 0
          tree.focus
        end
      end
      cancel.on(:press) { form.resume }
      form.wait
      chosen
    ensure
      tree&.close_preview
    end

  end
end
