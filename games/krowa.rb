# encoding: UTF-8

require_relative "base"
require_relative "public_event_replay"
require_relative "../lib/hidden_submissions"
require_relative "krowa_support/word_bank"
require_relative "krowa_support/presentation"
require_relative "krowa_support/saved_secret"

require_relative "../lib/game_room_localization"

module GameRoomGames
  using GameRoomLocalization::Translations
  # Rules and deterministic replay only. Room membership, invites, observers,
  # reconnects and the ordered event log belong to the shared Game Room stack.
  class Krowa < Base
    include PublicEventReplay
    def round_ended?(history:, **context)
      history.any? { |entry| entry.kind == :solution } || super(history: history, **context)
    end
    def round_timing_end_kinds; [:solution]; end
    def tournament_private_protocol?; true; end
    def tournament_publication_problem(player_count:, options:)
      options['variant'] == 'race' ? super : :non_competing_player
    end
    include KrowaPresentation
    include KrowaSavedSecret
    include HiddenSubmissions::Cleanup

    LEGACY_TOWER_ATTEMPT_LIMITS = {3 => 15, 4 => 24, 5 => 30,
      6 => 42, 7 => 49, 8 => 64}.freeze
    TOWER_ATTEMPT_LIMITS = {3 => 10, 4 => 14, 5 => 19,
      6 => 25, 7 => 32, 8 => 40}.freeze
    TOWER_BALANCE_RULE = 'tower_balance_v2'.freeze

    def initialize(bank: KrowaWordBank.default)
      @bank = bank
    end

    def build_session_game; self.class.new(bank: @bank); end

    def concurrent_session_input?(before, after, selection)
      selection["kind"].to_s == "question" && selection["action"].to_s == "submit" &&
        before.state[:options]["variant"] == "race" && after.state[:options]["variant"] == "race" &&
        before.state[:phase] == :active && after.state[:phase] == :active &&
        before.state[:round] == after.state[:round] && before.state[:commitment] == after.state[:commitment]
    end

    def id; "krowa"; end
    def attempt_matches(word, solution); @bank.matches(word, solution); end
    def notification_option_keys(options)
      case options["variant"]
      when "random", "race" then %w[variant length]
      when "tower", "tower_solo" then %w[variant tower_mode]
      else %w[variant]
      end
    end
    def notification_variant(options)
      options = normalize_options(options) if %w[tower tower_solo].include?(options["variant"])
      length = notification_choice(options, "length") if notification_option_keys(options).include?("length")
      length = options["length"].to_i.zero? ? _("random word length") : (_("%{count} letters") % {count: options["length"]}) if length
      [notification_choice(options, "variant"), notification_choice(options, "tower_mode"), length].compact.join(", ")
    end
    def controller_change_phase_error(_replay)
      _("The current game contains private data that cannot be transferred at this stage.")
    end
    def name; _("Krowa"); end

    def short_description
      _("Guess the hidden Polish noun using clues about how many letters are in the right places.")
    end
    def minimum_players; 1; end
    def minimum_players_for_options(options)
      single_player_mode?(normalize_options(options)) ? 1 : 2
    end
    def maximum_players_for_options(options)
      single_player_mode?(normalize_options(options)) ? 1 : maximum_players
    end
    def maximum_players; 8; end
    def perfect_information?; false; end
    def requires_server_clock?; true; end

    def precise_action_clock?; true; end
    def supports_leaderboards?; true; end

    def tournament_placement_result(replay, options:)
      result = super
      leaders = replay.state.fetch(:winners)
      leaders.empty? ? result : result.merge(winners: leaders.dup, draw: false)
    end

    def tournament_shared_leaders_result(replay, options:)
      result = super
      return result unless replay.state[:options]['variant'] == 'race' && !result[:winners].empty?
      result.merge(places: race_places(replay.state))
    end

    def personal_settings_label; _("Krowa settings"); end
    def personal_settings_action; :show_krowa_settings; end
    def private_table_required?(options); options["variant"] == "daily"; end

    def build_client(program, **services)
      require_relative "krowa_support/client"
      KrowaClient.new(program, self, server_tables: services[:server_tables], transport: services[:transport])
    end

    def build_start_guard(program, user:, **services)
      require_relative "krowa_support/daily_access"
      KrowaDailyAccess.new(program, user: user, server_tables: services[:server_tables])
    end

    def build_leaderboard_client(program, **services)
      build_client(program, **services)
    end

    def waiting_view_spec(_viewer, history_empty_label: nil)
      GameRoomLayout::ViewSpec.new(history_empty_label: history_empty_label,
        status_commands: krowa_status_commands)
    end

    def table_join_error(options, viewer:, owner:)
      return nil if same_user?(viewer, owner)
      return _("Daily Krowa cannot be observed or played at another person's table.") if options["variant"] == "daily"

      nil
    end

    def join_as_observer?(options, viewer:, owner:)
      !same_user?(viewer, owner) && (options["variant"] == "random" || solo_tower?(options))
    end

    def role_selection_allowed?(options)
      !%w[daily random].include?(options["variant"]) && !solo_tower?(options)
    end

    def table_invitations_allowed?(options)
      options["variant"] != "daily"
    end

    def run_room_command(program, command, viewer:, **services)
      return false unless command.to_s == "krowa_gallery"

      client = build_client(program, **services)
      client.open_gallery
      true
    ensure
      client&.close
    end

    def leave_confirmation(replay, viewer, own_table:)
      return nil if replay == nil || replay.finished?
      return nil unless replay.state.to_h.dig(:options, "variant").to_s == "daily"
      return nil unless replay.players.any? { |player| same_user?(player, viewer) }

      warning = _("If you leave the table, today's Daily Krowa will remain unavailable even if you have not guessed the word or surrendered. Are you sure you want to leave?")
      own_table ? "#{warning} #{_("The table will be closed.")}" : warning
    end

    def action_confirmation(selection, replay, actor)
      return unless selection["kind"] == "command" && selection["action"] == "surrender"
      state = replay.state
      return unless tower?(state) && state[:phase] == :active && owner?(state, actor)

      _("Surrender Word Tower and end the game?")
    end

    def option_definitions
      [
        choice("variant", _("Krowa variant"), "daily", [
          ["daily", _("Daily Krowa")], ["random", _("Random word")],
          ["race", _("Race")], ["tower", _("Word Tower")]
        ]),
        choice("tower_mode", _("Word Tower mode"), "team", [
          ["team", _("Play as a team")], ["solo", _("Play solo")]
        ], visible_if: {"variant" => "tower"}),
        choice("length", _("Number of letters"), 0,
          [[0, _("Random")]] + (3..13).map { |size| [size, size.to_s] },
          visible_if: ->(options) { %w[random race].include?(options["variant"]) }),
        choice("race_scoring", _("Scoring criterion"), "attempts", [
          ["attempts", _("Number of attempts")], ["time", _("Guessing time")]
        ], visible_if: ->(options) { options["variant"] == "race" })
      ]
    end

    def tower_attempt_limit(length, legacy: false)
      limits = legacy ? LEGACY_TOWER_ATTEMPT_LIMITS : TOWER_ATTEMPT_LIMITS
      limits.fetch(length.to_i)
    end

    def save_game_error(replay)
      variant = replay.state.to_h.dig(:options, "variant").to_s
      return _("Saving is available only in Race and Word Tower.") if %w[daily random].include?(variant)
      return _("Wait until the current word and all attempts have been checked before saving.") unless replay.state[:phase] == :active && replay.state[:pending].empty?

      super
    end

    def normalize_word(word)
      @bank.normalize(word)
    end

    def normalize_options(values)
      values = values.merge("variant" => "tower", "tower_mode" => "solo") if option_source_value(values, "variant") == "tower_solo"
      super(values).tap do |options|
        options.delete("tower_mode") unless options["variant"] == "tower"
        day = values.to_h["__daily_day"]
        options["__daily_day"] = day if options["variant"] == "daily" && /\A\d{4}-\d{2}-\d{2}\z/.match?(day.to_s)
        assignment = values.to_h["__daily_assignment"]
        if options["variant"] == "daily" && assignment.is_a?(String) && assignment.bytesize <= 512
          options["__daily_assignment"] = assignment
        end
      end
    end

    def remembered_table_creation_options(values)
      return super unless option_source_value(values, "variant") == "tower_solo"

      super(values.merge("variant" => "tower", "tower_mode" => "solo"))
    end

    def new_game_options(values)
      normalize_options(values).reject { |key, _| %w[__daily_day __daily_assignment].include?(key) }
    end

    def bot_reward(replay, player)
      return super unless replay.finished? && !tower?(replay.state)
      return 0.0 if replay.state[:winners].empty?
      replay.state[:winners].any? { |winner| same_user?(winner, player) } ? 1.0 : -1.0
    end

    def options_error(options, player_count: nil)
      return nil if player_count.nil?
      if single_player_mode?(options)
        return nil if player_count == 1
        return _("Solo Word Tower is for exactly one player. Other people may observe.") if solo_tower?(options)
        return _("This variant is for exactly one player. Other people may only observe Random word.")
      end

      minimum = 2
      return nil if player_count.between?(minimum, maximum_players)
      _("This variant requires %{minimum} to %{maximum} players.") % {minimum: minimum, maximum: maximum_players}
    end

    def options_summary(options)
      options = normalize_options(options)
      label = notification_choice(options, "variant")
      length = options["length"].to_i.zero? ? _("random length") : _("%{count} letters") % {count: options["length"]}
      score = options["race_scoring"] == "time" ? _("by time") : _("by number of attempts")
      return _("%{variant}; 3 to 9 letters") % {variant: label} if options["variant"] == "daily"
      return _("%{variant}; 3 to 8 letters; attempt limit depends on word length") % {
        variant: notification_variant(options)
      } if options["variant"] == "tower"
      options["variant"] == "race" ? "#{label}; #{length}; #{score}" : "#{label}; #{length}"
    end

    def initial_public_replay_state(players, session)
      options = options_from_json(session["options"])
      phase = options_error(options, player_count: players.length) ? :invalid : :setup
      {options: options, phase: phase, round: 0, length: 0, started_ms: 0,
        players: players, pending: {}, attempts: [], results: {}, completed: [],
        used_words: [], turn: 0, commitment: nil, nonce: nil, solution: nil,
        last_solution: nil, day: nil, reason: nil, winners: [], vocabulary: [],
        surrender_words: {}}
    end

    def public_replay_cache_minimum; 16; end

    # Only the public log goes into the framework checkpoint. The host's
    # active solution is kept separately in its vault until the public reveal.
    def reduce_public_events(state, events, repository, session, _seen, history)
      events.each_with_index do |event, index|
        break if [:invalid, :finished].include?(state[:phase])
        sender = repository.actor_of(event, session)
        actor = state[:players].find { |player| same_user?(player, sender) }
        next unless actor && apply_event(state, event, actor, repository.event_id(event).to_i, history)
        if event['action'] == 'krowa_word'
          HiddenSubmissions::Cleanup.start(state, session) unless state[:answer_cleanup]
          HiddenSubmissions::Cleanup.confirm(state, "krowa:#{state[:round]}", {actor => state[:commitment]})
        end
        yield event, index
      end
    end

    def public_replay_result(state, accepted, history)
      players = state[:players]
      finished = [:finished, :invalid].include?(state[:phase])
      Replay.new(board: [], players: players,
        current_player: tower?(state) && state[:phase] == :active ? players[state[:turn]] : nil,
        winner: finished ? state[:winners].first : nil,
        draw: finished && state[:winners].empty?, accepted_events: accepted,
        history: history, state: state)
    end
    private :initial_public_replay_state, :public_replay_cache_minimum, :reduce_public_events, :public_replay_result

    def action_for(selection, replay, actor, context: nil)
      return [:finished, nil] if replay.finished?
      state = replay.state
      player = replay.players.find { |name| same_user?(name, actor) }
      return [:not_player, nil] unless player
      kind, action = selection["kind"].to_s, selection["action"].to_s
      if kind == "automatic" && owner?(state, player)
        return automatic_plan(action, state, player, context)
      end
      return [:waiting, nil] unless state[:phase] == :active
      if kind == "question" && %w[submit add_word].include?(action)
        return [:stale, nil] unless selection["question_id"] == "krowa-answer-#{state[:round]}"
        return [:add_word_unavailable, nil] if action == "add_word" && !user_vocabulary_allowed?(state)
        word = @bank.normalize(selection["answer"])
        local = Array(context&.local_data&.fetch("dictionary", []))
        adding = user_vocabulary_allowed?(state) && (action == "add_word" || local.include?(word))
        return [:unknown_noun, nil] if adding && !valid_added_word?(word)
        extra = adding ? [word] : []
        status = guess_status(state, player, word, extra: extra)
        return [status, nil] unless status == :ok
        return [:clock, nil] unless context&.now
        ordinal = attempts_for(state, player).length + 1
        elapsed = [(context.now.to_f * 1000).round - state[:started_ms], 0].max
        plan = event_plan("krowa_guess", "#{state[:round]}|#{ordinal}|#{word}|#{elapsed}")
        if adding && (!known_word?(state, word) || action == "add_word")
          plan.events.unshift(EventCommand.new(action: "krowa_vocab", value: word))
        end
        return [:ok, plan]
      end
      if kind == "command" && action == "surrender"
        return [:not_host, nil] if tower?(state) && !owner?(state, player)
        return [:stale, nil] if selection.key?("round") && selection["round"] != state[:round]
        return [:finished, nil] if !tower?(state) && state[:results].key?(player)
        return [:pending, nil] unless state[:pending].empty? || (!tower?(state) && !state[:pending].key?(player))
        return [:ok, event_plan("krowa_surrender", state[:round].to_s)]
      end
      if kind == "command" && action == "reroll" && %w[random race].include?(state[:options]["variant"])
        return [:not_host, nil] unless owner?(state, player)
        return [:stale, nil] if selection.key?("round") && selection["round"] != state[:round]
        return [:pending, nil] unless state[:pending].empty?
        return [:ok, event_plan("krowa_reroll", state[:round].to_s)]
      end
      [:invalid, nil]
    end

    def automatic_action(replay, actor, context: nil)
      return nil unless owner?(replay.state, actor)
      action = case replay.state[:phase]
      when :setup then "prepare"
      when :active
        if !replay.state[:pending].empty?
          "evaluate"
        end
      when :revealing then "reveal"
      end
      action && {"kind" => "automatic", "action" => action}
    end

    def active_actors(replay)
      return [] unless replay.state[:phase] == :active
      return [replay.current_player] if tower?(replay.state)
      replay.players.reject { |player| replay.state[:results].key?(player) }
    end

    def required_decision_key(replay, viewer)
      return nil if replay == nil || replay.finished?
      return super if tower?(replay.state)
      return nil unless active_actors(replay).any? { |actor| same_user?(actor, viewer) }
      [:word, replay.state[:round]]
    end

    def move_error(status)
      {
        wrong_length: _("Wrong number of letters."), unknown_noun: _("This noun is not in the dictionary."),
        duplicate: _("This word has already been tried."), pending: _("The attempt is waiting to be checked."),
        not_your_turn: _("Another person is playing now."), waiting: _("Wait for the round to start."),
        not_player: _("An observer does not take part in the game."), not_host: _("Only the host can do this."),
        missing_secret: _("The saved secret is unavailable. The game cannot check attempts until it is restored."),
        local_storage_unavailable: _("The secret could not be saved locally. The word has not been started; please try again."),
        clock: _("Could not retrieve the server time."), stale: _("Another word has already started."),
        add_word_unavailable: _("Custom words can be added only in a single-player Random word game.")
      }.fetch(status) { super }
    end

    private

    def choice(key, label, default, values, visible_if: nil)
      OptionDefinition.new(key: key, label: label, kind: :choice, default: default,
        visible_if: visible_if,
        choices: values.map { |value, text| OptionChoice.new(value: value, label: text) })
    end

    def krowa_status_commands
      [GameSurfaces::Command.new(id: "krowa_gallery", label: _("Krowa gallery"))]
    end

    def tower?(state); state[:options]["variant"] == "tower"; end
    def single_player_mode?(options)
      %w[daily random].include?(options["variant"]) || solo_tower?(options)
    end
    def solo_tower?(options)
      options["variant"] == "tower_solo" || (options["variant"] == "tower" && options["tower_mode"] == "solo")
    end
    def owner?(state, actor); same_user?(state[:players].first, actor); end
    def user_vocabulary_allowed?(state)
      state[:players].length == 1 && state[:options]["variant"] == "random"
    end

    def solo_variant?(state)
      %w[random daily].include?(state[:options]["variant"])
    end

    def finish_word_if_ready(state)
      if state[:results].length == state[:players].length
        state[:phase], state[:reason] = :revealing, :complete
      elsif state[:options]["variant"] == "race" && state[:pending].empty? &&
          state[:results].length == state[:players].length - 1
        last = state[:players].find { |player| !state[:results].key?(player) }
        return if race_still_open_for?(state, last)
        state[:results][last] = {solved: false, attempts: attempts_for(state, last).length, race_closed: true}
        state[:phase], state[:reason] = :revealing, :complete
      end
    end

    def race_still_open_for?(state, player)
      solved_attempts = state[:results].values.filter_map do |result|
        result[:attempts].to_i if result[:solved]
      end
      return state[:last_contender_plays] if solved_attempts.empty?
      state[:options]["race_scoring"] == "attempts" && attempts_for(state, player).length < solved_attempts.min
    end

    def attempts_for(state, player)
      tower?(state) ? state[:attempts] : state[:attempts].select { |item| item[:player] == player }
    end

    def valid_added_word?(word)
      word.length.between?(3, 13) && /\A[a-ząćęłńóśźż]+\z/.match?(word)
    end

    def known_word?(state, word)
      return true if @bank.include?(word) || state[:vocabulary].include?(word)
      # A canonical daily assignment survives withdrawing its answer from
      # future draws. It authorizes only that answer, not all retired nouns.
      options = state[:options]
      options["variant"] == "daily" && @bank.historical?(word) && options["__daily_assignment"] &&
        @bank.assigned_daily(options["__daily_day"], options["__daily_assignment"]).last == word
    end

    def guess_status(state, player, word, extra: [], archived: false)
      return :finished if state[:results].key?(player)
      return :not_your_turn if tower?(state) && state[:players][state[:turn]] != player
      return :pending if state[:pending].key?(player)
      return :wrong_length if word.length != state[:length]
      # Only the already recorded attempt may use the retired list. Do not
      # add its word to the live vocabulary or expose the private answer.
      historical = archived && %w[race tower].include?(state[:options]["variant"]) &&
        @bank.normalize(word) == word && @bank.historical?(word)
      return :unknown_noun unless historical || known_word?(state, word) || extra.include?(word)
      return :duplicate if attempts_for(state, player).any? { |item| item[:word] == word }
      :ok
    end

    def envelope(state, actor, context, round = state[:round])
      return nil unless context&.hidden_submissions
      context.hidden_submissions.reveal(session_id: context.session_id,
        round_id: "krowa:#{round}", user: actor,
        commitment: round == state[:round] ? state[:commitment] : nil)
    end

    def automatic_plan(action, state, actor, context)
      return [:invalid, nil] unless context&.hidden_submissions && context.random_source
      case action
      when "prepare"
        return [:invalid, nil] unless state[:phase] == :setup
        return [:clock, nil] unless context.now && context.now.to_f.positive?
        round = state[:round] + 1
        stored = envelope(state, actor, context, round)
        if stored.nil?
          day, word = if state[:options]["variant"] == "daily"
            day = state[:options]["__daily_day"] || context.local_data.to_h["daily_day"]
            return [:clock, nil] unless /\A\d{4}-\d{2}-\d{2}\z/.match?(day.to_s)
            assignment = state[:options]["__daily_assignment"]
            return [:missing_secret, nil] unless assignment
            @bank.assigned_daily(day, assignment)
          else
            maximum = tower?(state) ? 8 : 13
            length = tower?(state) ? 0 : state[:options]["length"]
            [nil, @bank.choose(length: length, maximum: maximum, excluded: state[:used_words], random: context.random_source)]
          end
          stored = context.hidden_submissions.prepare(session_id: context.session_id,
            round_id: "krowa:#{round}", user: actor, payload: {"word" => word, "day" => day})
        end
        meta = [round, stored.payload["word"].length, (context.now.to_f * 1000).round, stored.payload["day"]]
        # The round event pins the end condition; already-revealed historical
        # draws must not become unfinished matches when the log is replayed.
        meta << "last_contender_plays" if state[:options]["variant"] == "race"
        meta << TOWER_BALANCE_RULE if tower?(state)
        commands = [EventCommand.new(action: "krowa_round", value: JSON.generate(meta)),
          EventCommand.new(action: "krowa_commit", value: stored.commitment)]
        [:ok, ActionPlan.new(events: commands)]
      when "evaluate"
        return [:invalid, nil] unless state[:phase] == :active && !state[:pending].empty?
        stored = envelope(state, actor, context)
        return [:missing_secret, nil] unless stored && context.hidden_submissions.verify(stored)
        pending = state[:pending].values.min_by { |item| item[:id] }
        matches = @bank.matches(pending[:word], stored.payload["word"])
        elapsed = pending[:elapsed]
        [:ok, event_plan("krowa_score", [state[:round], pending[:id], matches, elapsed].join("|"))]
      when "reveal"
        return [:invalid, nil] unless state[:phase] == :revealing
        stored = envelope(state, actor, context)
        return [:missing_secret, nil] unless stored && context.hidden_submissions.verify(stored)
        [:ok, ActionPlan.new(events: [EventCommand.new(action: "krowa_nonce", value: stored.nonce),
          EventCommand.new(action: "krowa_word", value: stored.payload["word"])])]
      else
        [:invalid, nil]
      end
    rescue HiddenSubmissions::StorageError
      [:local_storage_unavailable, nil]
    end

    def apply_round_start(state, actor, value)
      return false unless owner?(state, actor) && state[:phase] == :setup
      round, length, started, day, round_rule = JSON.parse(value)
      return false unless round.is_a?(Integer) && round == state[:round] + 1 && length.is_a?(Integer) && (3..13).cover?(length)
      return false unless started.is_a?(Integer) && started.positive?
      return false if tower?(state) && (length > 8 || ![nil, TOWER_BALANCE_RULE].include?(round_rule))
      return false if state[:options]["variant"] == "daily" && (length > 9 || !/\A\d{4}-\d{2}-\d{2}\z/.match?(day.to_s))
      configured = state[:options]["length"].to_i
      return false if %w[random race].include?(state[:options]["variant"]) && configured.positive? && length != configured
      state.merge!(round: round, length: length, started_ms: started, day: day, phase: :preparing,
        last_contender_plays: round_rule == "last_contender_plays", legacy_tower_limit: tower?(state) && round_rule.nil?,
        pending: {}, attempts: [], results: {}, commitment: nil, nonce: nil, solution: nil, reason: nil,
        turn: tower?(state) ? state[:turn] : 0, surrender_words: {})
      true
    end

    def apply_event(state, event, actor, event_id, history)
      action, value = event["action"].to_s, event["value"].to_s
      return false if [:finished, :invalid].include?(state[:phase])
      case action
      when "krowa_vocab"
        return false unless user_vocabulary_allowed?(state)
        return false unless state[:phase] == :active && valid_added_word?(value)
        state[:vocabulary] |= [value]
        history << entry(event_id, _("%{player} adds a noun: %{word}.") % {player: participant_name(actor), word: value}, actor, :dictionary)
      when "krowa_round"
        return apply_round_start(state, actor, value)
      when "krowa_commit"
        return false unless owner?(state, actor) && state[:phase] == :preparing && /\A[0-9a-f]{64}\z/.match?(value)
        state[:commitment], state[:phase] = value, :active
        announcement = solo_variant?(state) ? _("%{length} letters.") : _("Round %{round}. %{length} letters.")
        history << entry(event_id, announcement % {round: state[:round], length: state[:length]}, actor, :round_start)
      when "krowa_guess"
        round, ordinal, word, elapsed = value.split("|", 4)
        return false unless /\A\d+\z/.match?(round.to_s) && /\A\d+\z/.match?(ordinal.to_s)
        return false unless state[:phase] == :active && round.to_i == state[:round]
        return false unless guess_status(state, actor, word.to_s, archived: event['__archive_replay'] == true) == :ok
        return false unless /\A\d+\z/.match?(elapsed.to_s) && elapsed.to_i < (1 << 53)
        return false unless ordinal.to_i == attempts_for(state, actor).length + 1
        state[:pending][actor] = {id: event_id, player: actor, word: word, ordinal: ordinal.to_i, elapsed: elapsed.to_i}
      when "krowa_score"
        return false unless owner?(state, actor) && state[:phase] == :active
        parts = value.split("|")
        return false unless parts.length == 4 && parts.all? { |part| /\A\d+\z/.match?(part) }
        round, request_id, matches, elapsed = parts.map(&:to_i)
        pending = state[:pending].values.min_by { |item| item[:id] }
        return false unless pending && pending[:id] == request_id && round == state[:round] && matches.between?(0, state[:length]) && elapsed == pending[:elapsed]
        state[:pending].delete(pending[:player])
        trial = pending.merge(matches: matches, elapsed: elapsed, event_id: event_id)
        state[:attempts] << trial
        solo_tower = solo_tower?(state[:options])
        history << entry(event_id, trial_label(trial, state[:length], show_player: !solo_tower) + ".", pending[:player], :guess)
        if matches == state[:length]
          state[:results][pending[:player]] = {attempts: attempts_for(state, pending[:player]).length, elapsed: elapsed, solved: true}
          count = state[:results][pending[:player]][:attempts]
          solved = solved_announcement(pending[:player], count, show_player: !solo_tower)
          history << entry(event_id, solved, pending[:player], :solved)
          state[:phase], state[:reason] = :revealing, :solved if tower?(state)
        end
        if tower?(state)
          state[:turn] = (state[:turn] + 1) % state[:players].length
          if state[:phase] == :active && state[:attempts].length >= tower_attempt_limit(state[:length], legacy: state[:legacy_tower_limit])
            state[:phase], state[:reason] = :revealing, :limit
          end
        else
          finish_word_if_ready(state)
        end
      when "krowa_surrender"
        return false unless state[:phase] == :active && value == state[:round].to_s
        return false if state[:pending].key?(actor) || (tower?(state) && !state[:pending].empty?)
        if tower?(state)
          return false unless owner?(state, actor)
          state[:phase], state[:reason] = :revealing, :surrender
        else
          return false if state[:results].key?(actor)
          state[:results][actor] = {solved: false, attempts: attempts_for(state, actor).length}
          state[:surrender_words][actor] = nil if state[:options]["variant"] == "race"
          finish_word_if_ready(state)
        end
        history << entry(event_id, _("%{player} surrenders.") % {player: participant_name(actor)}, actor, :surrender)
      when "krowa_surrender_word"
        # A solution for one player never belongs to the shared event log.
        return false
      when "krowa_reroll"
        return false unless owner?(state, actor) && %w[random race].include?(state[:options]["variant"]) && state[:phase] == :active && state[:pending].empty? && value == state[:round].to_s
        state[:phase], state[:reason] = :revealing, :reroll
        message = state[:options]["variant"] == "race" ? _("The host changes the word. Race attempts and time start over.") : _("Drawing another word. Attempts start over.")
        history << entry(event_id, message, actor, :reroll)
      when "krowa_nonce"
        return false unless owner?(state, actor) && state[:phase] == :revealing && /\A[0-9a-f]{64}\z/.match?(value)
        state[:nonce] = value
      when "krowa_word"
        return false unless owner?(state, actor) && state[:phase] == :revealing && @bank.historical?(value) && value.length == state[:length]
        return false unless HiddenSubmissions::Commitment.valid?(payload: {"word" => value, "day" => state[:day]}, nonce: state[:nonce], commitment: state[:commitment])
        return false unless state[:attempts].all? { |trial| @bank.matches(trial[:word], value) == trial[:matches] }
        return false unless state[:surrender_words].values.compact.all? { |word| word == value }
        state[:solution] = state[:last_solution] = value
        state[:used_words] << value
        history << entry(event_id, _("Solution: %{word}.") % {word: value}, actor, :solution)
        if state[:reason] == :reroll
          state[:phase] = :setup
        elsif tower?(state) && state[:reason] == :solved
          state[:completed] << {word: value, attempts: state[:attempts].length}
          state[:phase] = :setup
        else
          state[:phase] = :finished
          state[:winners] = winners(state) unless tower?(state)
        end
      else
        return false
      end
      true
    rescue JSON::ParserError, TypeError, ArgumentError
      false
    end

    def winners(state)
      solved = state[:results].select { |_player, result| result[:solved] }
      metric = race_metric(state)
      best = solved.values.map { |result| result[metric] }.min
      solved.select { |_player, result| result[metric] == best }.keys
    end

    def race_metric(state)
      state[:options]['variant'] == 'race' && state[:options]['race_scoring'] == 'time' ? :elapsed : :attempts
    end

    def race_places(state)
      metric = race_metric(state)
      state[:players].group_by do |player|
        row = state[:results][player]
        row && row[:solved] ? [0, row.fetch(metric)] : [1, 0]
      end.sort_by(&:first).map(&:last)
    end

    def entry(event_id, text, actor, kind)
      HistoryEntry.new(key: "krowa:#{event_id}:#{kind}", event_id: event_id, text: text, actor: actor, kind: kind)
    end
  end
end
