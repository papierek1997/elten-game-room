require_relative "base"
require_relative "public_event_replay"
require_relative "../lib/hidden_submissions"

require_relative "../lib/game_room_localization"
require_relative "categories/catalog"

GameRoomServerRandom.register('categories', %w[category_round])

module GameRoomGames
  using GameRoomLocalization::Translations
  class Categories < Base
    def round_pause_seconds(_replay); GameRoomRoundPause::SECONDS; end
    def round_pause_deadline(replay); replay.state[:resume_at] if replay.state[:phase] == :round_complete; end
    def tournament_small_point_policy(options:)
      tournament_target_small_points(normalize_options(options).fetch('target_score'))
    end

    include HiddenSubmissions::Cleanup
    include TimedSubmissionReplay
    def tournament_private_protocol?; true; end
    LEGACY_EASY_CATEGORY_IDS = %w[
      country city name animal plant thing profession food color
    ].freeze
    LEGACY_MEDIUM_CATEGORY_IDS = (LEGACY_EASY_CATEGORY_IDS + %w[
      surname famous_person sport vehicle clothing body_part building musical_instrument book
    ]).freeze
    LEGACY_HARD_CATEGORY_IDS = (LEGACY_MEDIUM_CATEGORY_IDS + %w[
      film song music_group river mountain island language invention chemical_element
    ]).freeze
    V2_MEDIUM_CATEGORY_IDS = (LEGACY_EASY_CATEGORY_IDS + %w[
      drink known_athlete sport vehicle clothing body_part tool musical_instrument book
    ]).freeze
    V2_HARD_CATEGORY_IDS = (V2_MEDIUM_CATEGORY_IDS + %w[
      film song music_group river mountain island language known_actor known_writer
    ]).freeze
    CATALOG_CATEGORY_IDS = CategoriesCatalog::IDS
    # Append-only wire positions. Old round masks must keep their meaning.
    CATEGORY_IDS = ((LEGACY_HARD_CATEGORY_IDS + %w[drink known_athlete tool known_actor known_writer]) | CATALOG_CATEGORY_IDS).freeze
    CATEGORY_INDEX = CATEGORY_IDS.each_with_index.to_h.freeze
    CATEGORY_VERSION_KEY = 'category_version'.freeze
    ORIGINAL_CATALOG_VERSION = 3
    CUMULATIVE_CATALOG_VERSION = 4
    CURRENT_CATEGORY_VERSION = 5
    LEGACY_CATEGORY_SETS = {
      'easy' => LEGACY_EASY_CATEGORY_IDS,
      'medium' => LEGACY_MEDIUM_CATEGORY_IDS,
      'hard' => LEGACY_HARD_CATEGORY_IDS
    }.freeze
    CATEGORY_SETS = {
      1 => LEGACY_CATEGORY_SETS,
      2 => { 'easy' => LEGACY_EASY_CATEGORY_IDS, 'medium' => V2_MEDIUM_CATEGORY_IDS, 'hard' => V2_HARD_CATEGORY_IDS }.freeze,
      # Seeded rounds reconstruct their categories from the pool at creation.
      ORIGINAL_CATALOG_VERSION => CategoriesCatalog::BY_DIFFICULTY,
      CUMULATIVE_CATALOG_VERSION => CategoriesCatalog::POOLS,
      CURRENT_CATEGORY_VERSION => CategoriesCatalog::POOLS
    }.freeze
    CATEGORY_SET_CUSTOM = "custom".freeze
    ROUND_CATEGORY_ENCODING_PREFIX = "m:".freeze
    DEFAULT_CUSTOM_CATEGORY_MASK = 0
    ROUND_CATEGORY_COUNTS = (1..9).to_a.freeze
    ANSWER_MAX_LENGTH = 48
    JUDGE_ROTATING = "rotating".freeze
    JUDGE_MASTER = "master".freeze
    TIE_EXTRA_CYCLE = "extra_cycle".freeze
    TIE_SHARED = "shared".freeze
    LANGUAGE_LETTERS = {
      "pl" => %w[A B C D E F G H I J K L M N O P R S T U W Z],
      "en" => ("A".."Z").to_a
    }.freeze
    MINIMUM_ROUND_TIME = 10
    MAXIMUM_ROUND_TIME = 3_600
    DEADLINE_SUBMISSION_GRACE = 3
    NEXT_ROUND_PAUSE = GameRoomRoundPause::SECONDS
    DECISION_POINTS = {
      "unique" => 2,
      "partial" => 1,
      "duplicate" => 1,
      "incorrect" => 0
    }.freeze
    REVIEW_DECISION_CODES = {
      "unique" => "u",
      "partial" => "p",
      "duplicate" => "d",
      "incorrect" => "i"
    }.freeze
    REVIEW_CODE_DECISIONS = REVIEW_DECISION_CODES.invert.freeze

    def notification_option_keys(_options); %w[answer_language target_score separate_letters]; end
    def content_language_option_key; "answer_language"; end
    def notification_variant(options)
      parts = [notification_choice(options, "answer_language"), notification_points(options, "target_score")]
      parts << _("Separate letter for each category") if normalize_options(options)['separate_letters']
      parts.compact.join(", ")
    end

    def id
      "categories"
    end

    def controller_change_phase_error(replay)
      _("The current game contains private data that cannot be transferred at this stage.") if
        %i[answering revealing].include?(replay.state[:phase])
    end

    def save_game_error(_replay)
      _("Saving is not supported for this game.")
    end

    def supports_saved_games?
      false
    end

    def name
      _("Countries and cities")
    end

    def short_description
      _("Think of answers that fit the chosen letter and categories.")
    end

    def default_options
      normalize_options(CATEGORY_VERSION_KEY => CURRENT_CATEGORY_VERSION)
    end

    # Only a new table opts in. Existing options and their tournament hashes
    # remain in the original dialect, including the order of custom-mask bits.
    def table_creation_options(values = {})
      source = values.dup
      version = category_pool_version(source)
      unless catalog_version?(version)
        raw = option_source_value(source, 'custom_categories')
        if raw.is_a?(Integer)
          source['custom_categories'] = CATALOG_CATEGORY_IDS & categories_from_mask(custom_category_ids(version), raw)
        elsif raw.is_a?(Array)
          source['custom_categories'] = CATALOG_CATEGORY_IDS & raw.map(&:to_s)
        end
      end
      super(source.merge(CATEGORY_VERSION_KEY => CURRENT_CATEGORY_VERSION))
    end

    def remembered_table_creation_options(values)
      # The preceding build persisted only the version-2 checklist mask,
      # not its version. Convert once when opening the new-table editor.
      if option_source_value(values, 'custom_categories').is_a?(Integer)
        values = values.merge(CATEGORY_VERSION_KEY => 2)
      end
      table_creation_options(values)
    end

    def normalize_options(values)
      source = values.is_a?(Hash) ? values : {}
      result = super
      version = category_pool_version(source)
      result[CATEGORY_VERSION_KEY] = version if source.key?(CATEGORY_VERSION_KEY) || source.key?(:category_version)
      unless catalog_version?(version)
        raw = source.fetch('custom_categories') { source.fetch(:custom_categories, DEFAULT_CUSTOM_CATEGORY_MASK) }
        result['custom_categories'] = normalize_option_value(custom_category_definition(version), raw)
      end
      result
    end

    def effective_option_definitions(selected = {})
      definitions = super
      return definitions if selected.empty? || category_pool_version(selected) == CURRENT_CATEGORY_VERSION

      version = category_pool_version(selected)
      definitions.map do |definition|
        case definition.key
        when 'category_set' then category_set_definition(version)
        when 'custom_categories' then custom_category_definition(version)
        else definition
        end
      end
    end

    def minimum_players
      2
    end

    def maximum_players
      8
    end

    def rule_sections
      generated_rule_sections
    end

    def option_definitions
      [
        OptionDefinition.new(
          key: "judge_mode",
          label: _("Judge mode"),
          kind: :choice,
          default: JUDGE_ROTATING,
          choices: [
            OptionChoice.new(value: JUDGE_ROTATING, label: _("Rotating judge")),
            OptionChoice.new(value: JUDGE_MASTER, label: _("Table master judges every round"))
          ]
        ),
        OptionDefinition.new(
          key: "answer_language",
          label: _("Answer language"),
          kind: :choice,
          default: "pl",
          choices: [
            OptionChoice.new(value: "pl", label: _("Polish")),
            OptionChoice.new(value: "en", label: _("English"))
          ]
        ),
        category_set_definition(CURRENT_CATEGORY_VERSION),
        custom_category_definition(CURRENT_CATEGORY_VERSION),
        OptionDefinition.new(
          key: "round_category_count",
          label: _("Categories shown in each round"),
          kind: :choice,
          default: 6,
          choices: ROUND_CATEGORY_COUNTS.map do |count|
            OptionChoice.new(value: count, label: count.to_s)
          end
        ),
        OptionDefinition.new(key: "separate_letters", label: _("Separate letter for each category"),
          kind: :boolean, default: false),
        OptionDefinition.new(
          key: "round_time",
          label: _("Time for answers in seconds; 0 means no time limit"),
          kind: :integer,
          default: 90
        ),
        OptionDefinition.new(
          key: "target_score",
          label: _("Target score"),
          kind: :integer,
          default: 50
        ),
        OptionDefinition.new(
          key: "tie_mode",
          label: _("Tied lead at the end"),
          kind: :choice,
          default: TIE_EXTRA_CYCLE,
          choices: [
            OptionChoice.new(value: TIE_EXTRA_CYCLE, label: _("Play another complete cycle")),
            OptionChoice.new(value: TIE_SHARED, label: _("Allow a shared victory"))
          ]
        )
      ]
    end

    def options_error(options, player_count: nil)
      return _("The selected category pool is not supported.") unless CATEGORY_SETS.key?(category_pool_version(options))
      return _("The target score must be between 10 and 1000 points.") if !options["target_score"].to_i.between?(10, 1_000)
      duration = options["round_time"].to_i
      if duration != 0 && !duration.between?(MINIMUM_ROUND_TIME, MAXIMUM_ROUND_TIME)
        return _("The answer time must be 0, or between %{minimum} and %{maximum} seconds.") % {
          minimum: MINIMUM_ROUND_TIME,
          maximum: MAXIMUM_ROUND_TIME
        }
      end
      return _("The selected answer language is not supported.") if !LANGUAGE_LETTERS.key?(options["answer_language"].to_s)
      return _("The selected category pool is not supported.") if !category_sets(category_pool_version(options)).key?(options["category_set"].to_s) && options["category_set"].to_s != CATEGORY_SET_CUSTOM
      return _("Select at least one category for the custom pool.") if selected_category_pool(options).empty?
      if !ROUND_CATEGORY_COUNTS.include?(options["round_category_count"].to_i)
        return _("The number of categories shown in a round must be between 1 and 9.")
      end
      if options["round_category_count"].to_i > selected_category_pool(options).length
        return _("The number of categories shown in a round cannot exceed the size of the selected pool.")
      end
      return _("A permanent judge requires at least two participants.") if options["judge_mode"] == JUDGE_MASTER && player_count != nil && player_count.to_i < 2

      nil
    end

    def options_summary(options)
      normalized = normalize_options(options)
      judge = normalized["judge_mode"] == JUDGE_MASTER ? _("table master judge") : _("rotating judge")
      language = normalized["answer_language"] == "pl" ? _("Polish") : _("English")
      pool = category_set_label(normalized["category_set"])
      time = normalized["round_time"].to_i == 0 ? _("no time limit") : _("%{seconds} seconds") % { seconds: normalized["round_time"] }
      count = normalized["round_category_count"]
      categories = n_("%{count} category per round", "%{count} categories per round", count) % { count: count }
      _("%{judge}; answers in %{language}; %{pool}; %{categories}; %{time}; target: %{target}") % {
        judge: judge,
        language: language,
        pool: pool,
        categories: categories,
        time: time,
        target: notification_points(normalized, "target_score")
      }
    end

    def surface_spec(replay, viewer)
      state = replay.state
      case state[:phase]
      when :answering
        answering_surface(state, viewer)
      when :revealing
        revealing_surface(state, viewer)
      when :review
        review_surface(state, viewer)
      else
        information_surface("categories_status", status_text(state, viewer))
      end
    end

    def game_field_header(replay, viewer)
      state = replay.state
      return name if state[:round].to_i <= 0

      return _("Round %{round}; judge: %{judge}") % {
        round: state[:round], judge: participant_name(state[:judge])
      } if state[:options]['separate_letters']

      _("Round %{round}; letter %{letter}; judge: %{judge}") % {
        round: state[:round],
        letter: state[:letter],
        judge: participant_name(state[:judge])
      }
    end

    # One native request can contain several commands, e.g. a full reveal.
    # The envelope (not each answer) carries the identity of the prompt.
    PromptCommand = Struct.new(:action, :value, :prompt_key, keyword_init: true)

    def action_for(selection, replay, actor, context: nil)
      return [:finished, nil] if replay.finished?
      state = replay.state
      status, plan = plan_selection(selection, state, actor, context)
      if status == :ok && (key = prompt_key(state, plan.events.first.action))
        first = plan.events.first
        plan.events[0] = PromptCommand.new(action: first.action, value: first.value, prompt_key: key)
      end
      [status, plan]
    end

    private def prompt_key(state, action)
      # Starting a round already has an authenticated attempt and draw.
      return if action == "category_round"
      if action.start_with?("review_", "round_score", "round_finished") || action == "participants_departed"
        "#{state[:attempt]}:#{state[:roster_revision]}"
      else
        # A concurrent answer is unaffected by another contestant leaving.
        state[:attempt].to_s
      end
    end

    private def plan_selection(selection, state, actor, context)
      kind = selection["kind"].to_s
      action = selection["action"].to_s

      return membership_plan(selection, state, actor, context) if kind == "membership"

      if kind == "answer_sheet" && action == "submit"
        return submit_answers(selection, state, actor, context)
      end
      if kind == "review" && action == "change"
        return submit_review_change(selection, state, actor, authority: context&.table_owner)
      end
      if kind == "review" && action == "finish"
        return finish_review(selection, state, actor, authority: context&.table_owner)
      end
      if kind == "command"
        return command_action(action, state, actor, context)
      end
      if kind == "automatic"
        return automatic_plan(action, selection, state, actor, context)
      end

      [:invalid, nil]
    end

    def automatic_action(replay, actor, context: nil)
      state = replay.state
      if state[:phase] == :revealing
        if awaiting_answer_reveal?(state, actor)
          envelope = private_answer_envelope(state, actor, context)
          return surface_action("automatic", "reveal", "envelope" => envelope) if envelope != nil
        end
      end

      return nil if !owner?(state[:players], actor)

      case state[:phase]
      when :setup, :round_complete
        return surface_action("automatic", "start_round") if next_round_ready?(state, context&.now)
      when :answering
        if commitments_complete?(state) || closing_deadline_reached?(state, context&.now)
          return surface_action("automatic", "close_answers")
        end
      when :revealing
        return surface_action("automatic", "start_review") if reveals_complete?(state)
      when :review
        return surface_action("automatic", "score_round") if reviews_complete?(state)
      end
      nil
    rescue HiddenSubmissions::StorageError
      # Let action_for report the existing retryable status. A temporary file
      # lock must not turn the session runner into a permanent internal error.
      surface_action("automatic", "reveal")
    end

    def automatic_action_allowed?(replay, actor, table_owner:)
      return true if same_user?(actor, table_owner)

      state = replay.state
      state[:phase] == :revealing && awaiting_answer_reveal?(state, actor)
    end

    def automatic_action_due?(replay, actor, context: nil)
      state = replay.state
      return false unless owner?(state[:players], actor)
      return next_round_ready?(state, context&.now) if state[:phase] == :round_complete

      state[:phase] == :answering && closing_deadline_reached?(state, context&.now)
    end

    def automatic_surface_action(replay, actor, surface:, context: nil)
      state = replay.state
      return nil if state[:phase] != :answering || !includes_player?(state[:active_players], actor)
      return nil if player_hash_key?(state[:commitments], actor) || !deadline_reached?(state, context&.now)
      return nil if !surface.respond_to?(:submission_action)

      surface.submission_action
    end

    def automatic_actor(replay, viewer, table_owner:)
      state = replay.state
      return viewer if state[:phase] == :revealing && awaiting_answer_reveal?(state, viewer)
      super
    end

    def automatic_surface_identity(replay)
      [round_id(replay.state), replay.state[:phase]]
    end

    def automatic_storage_error(replay)
      return super unless replay.state[:phase] == :answering
      _("Your answers could not be saved on this device. They were not sent.")
    end

    def concurrent_session_input?(before, after, selection)
      selection["kind"].to_s == "answer_sheet" && selection["action"].to_s == "submit" &&
        before.state[:phase] == :answering && after.state[:phase] == :answering &&
        round_id(before.state) == round_id(after.state)
    end

    def timer_announcements(replay, viewer, now: nil)
      state = replay.state
      now ||= GameRoomSessionClock.for_state(state).to_i
      return [] if state[:phase] != :answering || state[:deadline].to_i <= 0

      remaining = state[:deadline].to_i - now.to_i
      announcements = []
      if state[:options].fetch('round_time').to_i >= 20 && remaining.between?(1, 20)
        text = remaining == 20 ? _("20 seconds remain.") :
          n_('%{seconds} second', '%{seconds} seconds', remaining) % {seconds: remaining}
        announcements << ["categories:#{round_id(state)}:twenty", text, "buzzer2", :skip_on_reconstruction]
      end
      if remaining <= 0
        announcements << ["categories:#{round_id(state)}:expired", _("Time is up."), "buzzer", :skip_on_reconstruction]
      end
      announcements
    end

    def event_sound_cues(event:, before_replay:, after_replay:, history:, viewer:, random_variant:)
      "play" if event["action"] == "answer_commit" && history.any? { |entry| entry.kind == :submission }
    end

    def participant_status(replay, participant, connected: true)
      state = replay.state
      permanent = state.dig(:options, 'judge_mode') == JUDGE_MASTER
      judge = permanent ? state[:permanent_judge] : state[:judge]
      if connected && same_user?(judge, participant) && (permanent || !eliminated_from_game?(replay, participant))
        return state[:phase] == :review ? _("judging") : _("judge")
      end
      return super { _("eliminated") } if eliminated_from_game?(replay, participant)
      return super unless connected
      return _("finished") if state[:phase] == :finished
      return nil if !includes_player?(state[:active_players], participant)

      case state[:phase]
      when :answering
        player_hash_key?(state[:commitments], participant) ? _("finished writing") : _("writing")
      when :revealing
        _("waiting to reveal") if awaiting_answer_reveal?(state, participant)
      when :review
        _("waiting for the judge")
      else
        _("waiting for the next round")
      end
    end

    def tournament_export_scores(replay, options:)
      participant_scores(replay)
    end

    def tournament_scored_checkpoint(replay, options:)
      replay.state[:tournament_checkpoint] ||
        {'status'=>replay.state.fetch(:completed_rounds).zero? ? 'none' : 'unsupported'}
    end

    def tournament_ranking_result(replay, options:)
      outcome = tournament_export_result(replay, options: options)
      outcome.merge(winners: replay.state.fetch(:winners).dup, draw: false)
    end

    def tournament_competitive_roster?(player_count:, options: {})
      normalize_options(options)['judge_mode'] != JUDGE_MASTER
    end

    def participant_scores(replay)
      replay.state[:scores].dup
    end

    def shortcut_features
      [:turn, :remaining_time, :scores, :round_summary]
    end

    def duration_shortcuts?; false; end

    def shortcut_feature_data(feature, replay, viewer)
      state = replay.state
      case feature.to_sym
      when :turn
        { message: letter_and_judge_text(state) }
      when :remaining_time
        { message: remaining_time_text(state) }
      when :scores
        { message: scores_text(state, sorted: true) }
      when :round_summary
        { message: cycle_status_text(state) }
      else
        super
      end
    end

    def describe_event(event, repository, replay, viewer)
      action = event["action"].to_s
      actor = repository.actor_of(event)
      event_id = repository.event_id(event)
      entries = GameRoomSnapshot.history_for_event(replay.history, event_id)
      if (action.start_with?("review_") || action == "review_commit") && same_user?(actor, viewer)
        if %w[review_unique review_partial review_duplicate review_incorrect review_correct].include?(action) &&
            entries.any? { |entry| entry.kind == :review }
          return [_("Assessed.")]
        end
        return []
      end
      # The final standings stay in history. The presenter speaks the
      # definitive result, including the winning score, after those standings.
      entries.filter_map { |entry| entry.text unless entry.kind == :result }
    end

    def result_text(replay)
      state = replay.state
      winners = state[:winners].to_a
      return nil if winners.empty?
      if winners.length == 1
        _("%{player} won the game with %{points} points.") % {
          player: participant_name(winners.first),
          points: state[:scores].fetch(winners.first, 0)
        }
      else
        _("Shared victory: %{players}, %{points} points.") % {
          players: winners.map { |player| participant_name(player) }.join(", "),
          points: state[:scores].fetch(winners.first, 0)
        }
      end
    end

    private

    def initial_state(players, options)
      {
        players: players,
        options: options,
        phase: :setup,
        round: 0,
        attempt: 0,
        completed_rounds: 0,
        judge: nil,
        letter: "",
        category_letters: {},
        deadline: 0,
        resume_at: 0,
        active_players: [],
        round_player_order: [],
        departed_players: [],
        roster_revision: 0,
        judge_queue: players.dup,
        permanent_judge: players.first,
        commitments: {},
        reveals: {},
        reveal_parts: {},
        decisions: {},
        review_finished: false,
        round_scores: {},
        round_categories: [],
        scores: contestants(players, options).each_with_object({}) { |player, result| result[player] = 0 },
        used_letters: [],
        final_end_round: nil,
        tie_break_players: nil,
        winners: []
      }
    end

    def answering_surface(state, viewer)
      if includes_player?(state[:active_players], viewer) && !player_hash_key?(state[:commitments], viewer)
        sheet = GameSurfaces::AnswerSheetSpec.new(
          id: round_id(state),
          title: game_field_header(Replay.new(state: state), viewer),
          fields: round_category_ids(state).map do |category|
            GameSurfaces::AnswerField.new(
              id: category,
              label: _("%{category} for letter %{letter}") % {
                category: category_label(category),
                letter: answer_letter_label(round_letter(state, category))
              },
              required: false,
              max_length: ANSWER_MAX_LENGTH
            )
          end,
          submit_label: _("Finish answering")
        )
        return sheet
      end

      message = if same_user?(state[:judge], viewer)
        _("You are the judge. Wait until all players finish answering.")
      elsif player_hash_key?(state[:commitments], viewer)
        _("Your answers were submitted. Waiting for the other players.")
      else
        _("Waiting for the players to finish answering.")
      end
      information_surface("answering_status", message)
    end

    def revealing_surface(state, viewer)
      message = if player_hash_key?(state[:reveals], viewer)
        _("Your answers have been revealed. Waiting for the other players.")
      elsif player_hash_key?(state[:commitments], viewer)
        _("Revealing your submitted answers.")
      else
        _("Waiting for submitted answers to be revealed.")
      end
      missing = state[:commitments].keys.reject { |player| player_hash_key?(state[:reveals], player) }
      unless missing.empty?
        message += " " + _("Waiting for answers from: %{players}.") % { players: missing.map { |player| participant_name(player) }.join(", ") }
        if room_owner?(state, viewer) || same_user?(state[:judge], viewer)
          message += " " + _("You can begin review without the missing answers.")
        end
      end
      with_review_commands(information_surface("revealing_status", message), state, viewer)
    end

    def review_surface(state, viewer)
      surface = if same_user?(state[:judge], viewer)
        review_spec(state)
      else
        information_surface(
          "review_waiting",
          _("%{judge} is reviewing the answers. Confirmed assessments will appear in the game history.") % {
            judge: participant_name(state[:judge])
          }
        )
      end
      with_cancel_command(surface, state, viewer)
    end

    def review_spec(state)
      GameSurfaces::ReviewSpec.new(
        id: "#{round_id(state)}-review-#{state[:roster_revision]}",
        header: state[:options]['separate_letters'] ? _("Review answers") :
          _("Review answers for letter %{letter}") % { letter: state[:letter] },
        # Keep the positional wire review_commit in its historical order.
        # Only presentation changes; item IDs still identify the same answers.
        items: review_items(state).sort_by { |item| round_category_ids(state).index(item[:category]) }.map do |item|
          GameSurfaces::ReviewItem.new(
            id: item[:id],
            author: "",
            category: round_category_label(state, item[:category]),
            answer: item[:answer],
            status: review_item_status(state, item),
            decision: state[:decisions][item[:id]],
            decision_ids: item[:players].length > 1 ? %w[duplicate incorrect] : %w[unique partial incorrect]
          )
        end,
        decisions: [
          GameSurfaces::ReviewDecision.new(id: "unique", label: _("Unique, 2 points")),
          GameSurfaces::ReviewDecision.new(id: "partial", label: _("Partially correct, 1 point")),
          GameSurfaces::ReviewDecision.new(id: "duplicate", label: _("Identical, 1 point")),
          GameSurfaces::ReviewDecision.new(id: "incorrect", label: _("Incorrect, 0 points"))
        ],
        empty_label: _("There are no non-empty answers to review"),
        submit_label: _("Finish review"),
        confirmation_hint: _("Enter confirms the assessment."),
        read_only: false
      )
    end

    def with_review_commands(surface, state, viewer)
      commands = []
      if room_owner?(state, viewer) || same_user?(state[:judge], viewer)
        commands << GameSurfaces::Command.new(
          id: "start_review",
          label: _("Begin review without missing answers"),
          enabled: true
        )
      end
      if room_owner?(state, viewer)
        commands << GameSurfaces::Command.new(
          id: "cancel_round",
          label: _("Cancel the round"),
          enabled: true
        )
      end
      commands.empty? ? surface : composite(surface, "status", commands)
    end

    def with_cancel_command(surface, state, viewer)
      return surface unless room_owner?(state, viewer)

      composite(
        surface,
        "review",
        [GameSurfaces::Command.new(id: "cancel_round", label: _("Cancel the round"), enabled: true)]
      )
    end

    def composite(surface, id, commands)
      GameSurfaces::CompositeSpec.new(
        parts: [
          GameSurfaces::SurfacePart.new(id: id, surface: surface),
          GameSurfaces::SurfacePart.new(
            id: "commands",
            surface: GameSurfaces::CommandPanelSpec.new(commands: commands)
          )
        ]
      )
    end

    def information_surface(id, message)
      GameSurfaces::QuestionSpec.new(
        id: id,
        prompt: name,
        mode: :information,
        value: message
      )
    end

    def submit_answers(selection, state, actor, context)
      return [:not_your_turn, nil] if state[:phase] != :answering || !includes_player?(state[:active_players], actor)
      return [:already_submitted, nil] if player_hash_key?(state[:commitments], actor)
      return [:invalid, nil] if context == nil || context.hidden_submissions == nil

      source = selection["answers"]
      return [:invalid, nil] if !source.respond_to?(:key?)
      answers = round_category_ids(state).each_with_object({}) do |category, result|
        answer = (source[category] || source[category.to_sym]).to_s.strip
        return [:answer_too_long, nil] if answer.length > ANSWER_MAX_LENGTH
        result[category] = answer
      end
      envelope = context.hidden_submissions.prepare(
        session_id: context.session_id,
        round_id: round_id(state),
        user: actor,
        payload: answers
      )
      [:ok, event_plan("answer_commit", envelope.commitment)]
    rescue HiddenSubmissions::StorageError
      [:local_storage_unavailable, nil]
    end

    def submit_review_change(selection, state, actor, authority: nil)
      return [:not_your_turn, nil] if state[:phase] != :review || !reviewing_actor?(state, actor, authority)
      return [:already_submitted, nil] if state[:review_finished]

      item = review_item_by_id(state, selection["item_id"])
      return [:invalid, nil] if item == nil
      decision = selection["decision"].to_s
      if decision.empty?
        return [:invalid, nil] if !state[:decisions].key?(item[:id])
        return [:ok, event_plan("review_clear", item[:id])]
      end
      return [:invalid, nil] if !review_decision_allowed?(item, decision)
      return [:invalid, nil] if state[:decisions][item[:id]] == decision

      [:ok, event_plan("review_#{decision}", item[:id])]
    end

    def finish_review(selection, state, actor, authority: nil)
      return [:not_your_turn, nil] if state[:phase] != :review || !reviewing_actor?(state, actor, authority)
      return [:already_submitted, nil] if state[:review_finished]
      source = selection["decisions"]
      return [:invalid, nil] if !source.respond_to?(:key?)

      items = review_items(state)
      expected_ids = items.map { |item| item[:id] }.sort
      supplied_ids = source.keys.map(&:to_s).sort
      return [:invalid, nil] if supplied_ids != expected_ids

      encoded = items.map do |item|
        decision = if source.key?(item[:id])
          source[item[:id]]
        elsif source.key?(item[:id].to_sym)
          source[item[:id].to_sym]
        end
        decision = decision.to_s
        return [:invalid, nil] if !review_decision_allowed?(item, decision)

        REVIEW_DECISION_CODES.fetch(decision)
      end.join

      [:ok, event_plan("review_commit", encoded)]
    end

    def command_action(action, state, actor, context)
      case action
      when "close_answers"
        return [:not_your_turn, nil] if state[:phase] != :answering || !owner?(state[:players], actor)
        [:ok, event_plan("answers_closed", state[:round])]
      when "start_review"
        allowed = owner?(state[:players], actor) || same_user?(state[:judge], actor)
        return [:not_your_turn, nil] if state[:phase] != :revealing || !allowed
        [:ok, event_plan("review_started", state[:round])]
      when "cancel_round"
        return [:not_your_turn, nil] if ![:revealing, :review].include?(state[:phase]) || !owner?(state[:players], actor)
        [:ok, event_plan("round_cancelled", state[:round])]
      else
        [:invalid, nil]
      end
    end

    def automatic_plan(action, selection, state, actor, context)
      case action
      when "start_round"
        return [:not_your_turn, nil] if !owner?(state[:players], actor) || ![:setup, :round_complete].include?(state[:phase])
        return [:invalid, nil] unless next_round_ready?(state, context&.now)
        if context.server_random
          duration = state[:options]['round_time'].to_i
          deadline = duration.positive? ? context.now.to_i + duration : 0
          command = GameRoomServerRandom.text_seed_command(action:'category_round',
            template:"#{state[:attempt]+1},#{state[:completed_rounds]+1},n:{seed},#{deadline}")
          return [:ok, ActionPlan.new(events:[command])]
        end
        available = available_letters(state[:options], state[:used_letters])
        draw = available.length == 1 ? 1 : context.random_source.roll(count: 1, sides: available.length).values.first
        letter = available[draw - 1]
        round = state[:completed_rounds] + 1
        attempt = state[:attempt] + 1
        judge = judge_index(state[:options], state[:players], round, state)
        duration = state[:options]["round_time"].to_i
        deadline = duration > 0 ? context.now.to_i + duration : 0
        categories = draw_categories(state[:options], draw, round) do |size|
          context.random_source.roll(count: 1, sides: size).values.first - 1
        end
        letters = draw_round_letters(state[:options], categories, letter) do |size|
          context.random_source.roll(count: 1, sides: size).values.first - 1
        end
        value = [attempt, round, judge, letters.join('.'), deadline, encode_round_categories(categories)].join(",")
        [:ok, event_plan("category_round", value)]
      when "close_answers"
        return [:not_your_turn, nil] if state[:phase] != :answering || !owner?(state[:players], actor)
        return [:invalid, nil] if !commitments_complete?(state) && !closing_deadline_reached?(state, context&.now)
        [:ok, event_plan("answers_closed", state[:round])]
      when "reveal"
        envelope = selection["envelope"] || private_answer_envelope(state, actor, context)
        return reveal_plan(envelope, state, actor, context)
      when "start_review"
        return [:not_your_turn, nil] if state[:phase] != :revealing || !owner?(state[:players], actor)
        return [:invalid, nil] if !reveals_complete?(state)
        [:ok, event_plan("review_started", state[:round])]
      when "score_round"
        return score_round_plan(state, actor)
      else
        [:invalid, nil]
      end
    rescue HiddenSubmissions::StorageError
      [:local_storage_unavailable, nil]
    end

    def private_answer_envelope(state, actor, context)
      return nil unless state[:phase] == :revealing && player_hash_key?(state[:commitments], actor)
      return nil unless context && context.hidden_submissions

      context.hidden_submissions.reveal(session_id: context.session_id,
        round_id: round_id(state), user: actor,
        commitment: player_hash_value(state[:commitments], actor))
    end

    def reveal_plan(envelope, state, actor, context)
      return [:invalid, nil] if state[:phase] != :revealing || envelope == nil
      return [:invalid, nil] if !same_user?(envelope.user, actor) || envelope.round_id.to_s != round_id(state)
      return [:invalid, nil] if envelope.session_id.to_i != context.session_id.to_i
      commitment = player_hash_value(state[:commitments], actor)
      return [:invalid, nil] if commitment.to_s.empty? || commitment != envelope.commitment || !context.hidden_submissions.verify(envelope)

      events = [EventCommand.new(action: "answer_nonce", value: envelope.nonce)]
      round_category_ids(state).each_with_index do |category, index|
        events << EventCommand.new(action: "answer_#{index}", value: envelope.payload.fetch(category, "").to_s)
      end
      [:ok, ActionPlan.new(events: events)]
    end

    def score_round_plan(state, actor)
      return [:not_your_turn, nil] if state[:phase] != :review || !owner?(state[:players], actor)
      return [:invalid, nil] if !reviews_complete?(state)

      scores = expected_round_scores(state)
      events = state[:active_players].each_with_index.map do |player, index|
        EventCommand.new(action: "round_score", value: "#{index},#{scores.fetch(player)}")
      end
      events << EventCommand.new(action: "round_finished", value: state[:round].to_s)
      [:ok, ActionPlan.new(events: events)]
    end

    def accept_reveal_part(state, actor, part, value, _event, _event_id, _history)
      return false if state[:phase] != :revealing || !player_hash_key?(state[:commitments], actor)
      return false if player_hash_key?(state[:reveals], actor)
      return false if part == :nonce && !/\A[0-9a-f]{64}\z/.match?(value)
      return false if part != :nonce && value.length > ANSWER_MAX_LENGTH

      player = canonical_player(state[:active_players], actor)
      parts = state[:reveal_parts][player] ||= {}
      return false if parts.key?(part)

      parts[part] = value
      categories = round_category_ids(state)
      complete = parts.key?(:nonce) && (0...categories.length).all? { |index| parts.key?(index) }
      if complete
        payload = categories.each_with_index.each_with_object({}) do |(category, index), result|
          result[category] = parts[index]
        end
        commitment = player_hash_value(state[:commitments], player)
        if HiddenSubmissions::Commitment.valid?(payload: payload, nonce: parts[:nonce], commitment: commitment)
          state[:reveals][player] = payload
          HiddenSubmissions::Cleanup.confirm(state, round_id(state), player => commitment)
        end
      end
      true
    end

    def settle_match_if_due(frame, input)
      state = frame.state
      frame.winner, frame.draw = update_match_ending(state, frame.history, input.id)
      return unless frame.winner || frame.draw

      state[:phase] = :finished
      frame.history << history_entry(input.id, scores_text(state, sorted: true), input.actor, :final_scores)
    end

    def update_match_ending(state, history, event_id)
      target = state[:options]["target_score"].to_i
      contestants = state[:tie_break_players].to_a
      contestants = remaining_contestants(state) if contestants.empty?
      highest = contestants.map { |player| player_hash_value(state[:scores], player).to_i }.max.to_i
      cycle = state[:options]["judge_mode"] == JUDGE_ROTATING ? remaining_players(state).length : 1
      if state[:final_end_round] == nil && highest >= target
        remaining = state[:options]["judge_mode"] == JUDGE_ROTATING ? state[:judge_queue].length : 0
        state[:final_end_round] = state[:completed_rounds] + remaining
        if remaining.positive?
          history << history_entry(event_id, _("The target score was reached. The final judge cycle has begun."), "", :final_cycle)
        end
      end
      return [nil, false] if state[:final_end_round] == nil || state[:completed_rounds] < state[:final_end_round]

      leaders = score_leaders(state, contestants)
      if leaders.length > 1 && state[:options]["tie_mode"] == TIE_EXTRA_CYCLE
        state[:tie_break_players] = leaders
        outside_judges = remaining_players(state).reject do |player|
          leaders.any? { |leader| same_user?(leader, player) }
        end
        state[:final_end_round] = state[:completed_rounds] + (outside_judges.empty? ? cycle : 1)
        message = if outside_judges.empty?
          _("The lead is tied. Another complete judge cycle will be played.")
        else
          _("The lead is tied. A tie-break will be played only by %{players}; the judge will be selected from the other participants.") % {
            players: leaders.map { |player| participant_name(player) }.join(", ")
          }
        end
        history << history_entry(event_id, message, "", :tie_cycle)
        return [nil, false]
      end

      state[:winners] = leaders
      state[:tie_break_players] = nil
      if leaders.length == 1
        history << history_entry(
          event_id,
          _("%{player} won the game.") % { player: participant_name(leaders.first) },
          leaders.first,
          :result
        )
        [leaders.first, false]
      else
        history << history_entry(
          event_id,
          _("The game ended with a shared victory: %{players}.") % {
            players: leaders.map { |player| participant_name(player) }.join(", ")
          },
          "",
          :result
        )
        [nil, true]
      end
    end

    def review_items(state)
      review_index(state).values
    end

    def review_index(state)
      state[:review_index] || build_review_index(state)
    end

    # A revealed sheet is fixed once judging begins. Preserve insertion order:
    # historical review_commit codes refer to positions, individual grades to IDs.
    def build_review_index(state)
      groups = {}
      categories = round_category_ids(state)
      state[:active_players].each_with_index do |player, player_index|
        player_index = state[:round_player_order].index(player) || player_index
        answers = player_hash_value(state[:reveals], player)
        next if !answers.respond_to?(:key?)
        categories.each_with_index do |category, category_index|
          answer = answers[category].to_s.strip
          next if answer.empty?
          group_key = [category, normalize_answer(answer)]
          group = groups[group_key] ||= {
            id: "#{state[:round]}:#{player_index}:#{category_index}",
            players: [],
            category: category,
            answer: answer
          }
          group[:players] << player
        end
      end
      groups.each_value.to_h { |group| [group[:id], group] }
    end

    def parse_review_commit(state, value)
      items = review_items(state)
      codes = value.to_s.chars
      return nil if codes.length != items.length

      items.each_with_index.each_with_object({}) do |(item, index), result|
        decision = REVIEW_CODE_DECISIONS[codes[index]]
        return nil if !review_decision_allowed?(item, decision)

        result[item[:id]] = decision
      end
    end

    def review_decision_allowed?(item, decision)
      allowed = item[:players].length > 1 ? %w[duplicate incorrect] : %w[unique partial incorrect]
      allowed.include?(decision.to_s)
    end

    def review_item_by_id(state, id)
      review_index(state)[id.to_s]
    end

    def review_item_status(state, item)
      decision = state[:decisions][item[:id]]
      return decision_label(decision) if decision != nil

      return nil if item[:players].length <= 1

      _("identical answer from %{count} players") % { count: item[:players].length }
    end

    def review_decision_text(item, decision)
      _("%{players}: %{category}: %{answer}; decision: %{decision}.") % {
        players: review_players_text(item),
        category: category_label(item[:category]),
        answer: item[:answer],
        decision: decision_label(decision)
      }
    end

    def review_change_text(item, previous, decision)
      _("%{players}: %{category}: %{answer}; the judge changed the decision from %{previous} to %{decision}.") % {
        players: review_players_text(item),
        category: category_label(item[:category]),
        answer: item[:answer],
        previous: decision_label(previous),
        decision: decision_label(decision)
      }
    end

    def review_clear_text(item, previous)
      _("%{players}: %{category}: %{answer}; the judge removed the assessment %{previous}.") % {
        players: review_players_text(item),
        category: category_label(item[:category]),
        answer: item[:answer],
        previous: decision_label(previous)
      }
    end

    def review_players_text(item)
      item[:players].map { |player| participant_name(player) }.join(", ")
    end

    def decision_label(decision)
      case decision.to_s
      when "unique" then _("unique, 2 points")
      when "partial" then _("partially correct, 1 point")
      when "duplicate" then _("identical, 1 point")
      when "incorrect" then _("incorrect, 0 points")
      else decision.to_s
      end
    end

    def expected_round_scores(state)
      scores = state[:active_players].each_with_object({}) { |player, result| result[player] = 0 }
      review_items(state).each do |item|
        decision = state[:decisions][item[:id]]
        points = DECISION_POINTS.fetch(decision.to_s, 0)
        item[:players].each { |player| scores[player] += points }
      end
      scores
    end

    def all_reviews_assessed?(state)
      review_items(state).all? { |item| state[:decisions].key?(item[:id]) }
    end

    def reviews_complete?(state)
      state[:review_finished] && all_reviews_assessed?(state)
    end

    def round_scores_complete?(state)
      expected = expected_round_scores(state)
      state[:active_players].all? do |player|
        player_hash_value(state[:round_scores], player).to_i == expected.fetch(player)
      end && state[:round_scores].length == state[:active_players].length
    end

    def commitments_complete?(state)
      state[:active_players].all? { |player| player_hash_key?(state[:commitments], player) }
    end

    def reveals_complete?(state)
      state[:commitments].keys.all? { |player| player_hash_key?(state[:reveals], player) }
    end

    def deadline_reached?(state, now)
      state[:deadline].to_i > 0 && now.to_i >= state[:deadline].to_i
    end

    def next_round_ready?(state, now)
      ready_at = state[:resume_at].to_i
      ready_at <= 0 || state[:round_pause_released] || (now || GameRoomSessionClock.for_state(state)).to_f >= ready_at
    end

    # These easy-to-confuse letter names need a short, familiar cue. Adverbs
    # avoid giving away a name, country, animal or another category answer.
    def answer_letter_label(letter)
      case letter
      when "M" then p_("drawn letter cue", "M as in more")
      when "N" then p_("drawn letter cue", "N as in never")
      else letter
      end
    end

    def closing_deadline_reached?(state, now)
      state[:deadline].to_i > 0 && now.to_i >= state[:deadline].to_i + DEADLINE_SUBMISSION_GRACE
    end

    def contestants(players, options)
      return players.drop(1) if options["judge_mode"] == JUDGE_MASTER

      players.dup
    end

    def contestants_for_round(players, judge, state = nil)
      tied = state == nil ? [] : state[:tie_break_players].to_a
      candidates = tied.empty? ? (state ? remaining_players(state) : players) : tied
      candidates.reject { |player| same_user?(player, judge) }
    end

    def judge_index(options, players, round, state = nil)
      return state ? (players.index(state[:permanent_judge]) || -1) : 0 if options["judge_mode"] == JUDGE_MASTER

      tied = state == nil ? [] : state[:tie_break_players].to_a
      judges = players.each_index.reject do |index|
        (state && includes_player?(state[:departed_players], players[index])) ||
          tied.any? { |player| same_user?(player, players[index]) }
      end
      if tied.empty? || judges.empty?
        queue = state && state[:judge_queue]
        candidates = queue && !queue.empty? ? queue : (state ? remaining_players(state) : players)
        return players.index(candidates.first) if state
        return (round.to_i - 1) % players.length
      end

      judges[(round.to_i - 1) % judges.length]
    end

    def available_letters(options, used)
      letters = LANGUAGE_LETTERS.fetch(options["answer_language"].to_s)
      remaining = letters.reject { |letter| used.include?(letter) }
      remaining.empty? ? letters : remaining
    end

    def category_set_definition(version)
      easy = catalog_version?(version) ? _("Easy, 29 categories") : _("Easy, 9 categories")
      medium, hard = case version
      when CUMULATIVE_CATALOG_VERSION, CURRENT_CATEGORY_VERSION then [_("Medium, 58 categories"), _("Hard, 86 categories")]
      when ORIGINAL_CATALOG_VERSION then [_("Medium, 29 categories"), _("Hard, 28 categories")]
      else [_("Medium, 18 categories"), _("Hard, 27 categories")]
      end
      OptionDefinition.new(key: "category_set", label: _("Category pool"), kind: :choice, default: "easy", choices: [
        OptionChoice.new(value: "easy", label: easy),
        OptionChoice.new(value: "medium", label: medium),
        OptionChoice.new(value: "hard", label: hard),
        OptionChoice.new(value: CATEGORY_SET_CUSTOM, label: _("Custom"))
      ])
    end

    def custom_category_definition(version)
      OptionDefinition.new(key: "custom_categories", label: _("Custom categories"),
        kind: :multiple_choice, default: catalog_version?(version) ? "0".freeze : DEFAULT_CUSTOM_CATEGORY_MASK,
        visible_if: { "category_set" => CATEGORY_SET_CUSTOM },
        choices: custom_category_ids(version).map do |category|
          OptionChoice.new(value: category, label: category_label(category))
        end)
    end

    def category_sets(version)
      CATEGORY_SETS.fetch(version, LEGACY_CATEGORY_SETS)
    end

    def catalog_version?(version)
      version.is_a?(Integer) && version.between?(ORIGINAL_CATALOG_VERSION, CURRENT_CATEGORY_VERSION)
    end

    def custom_category_ids(version)
      catalog_version?(version) ? CATALOG_CATEGORY_IDS : category_sets(version).fetch('hard')
    end

    def selected_category_pool(options)
      set = options["category_set"].to_s
      version = category_pool_version(options)
      sets = category_sets(version)
      return sets.fetch(set) if sets.key?(set)
      return [] if set != CATEGORY_SET_CUSTOM

      categories_from_mask(custom_category_ids(version), GameRoomOptionValues.integer_value(options["custom_categories"]))
    end

    def categories_from_mask(ids, mask)
      ids.each_with_index.filter_map do |category, index|
        category if (mask & (1 << index)) != 0
      end
    end

    def category_pool_version(options)
      options.fetch(CATEGORY_VERSION_KEY) { options.fetch(:category_version, 1) }
    end

    def draw_categories(options, random_value, round)
      pool = selected_category_pool(options)
      count = options["round_category_count"].to_i
      if category_pool_version(options) == CURRENT_CATEGORY_VERSION
        return pool.dup if count >= pool.size
        # Sample without replacement from the remaining entropy of the same
        # round, independent of the letter. Display in catalogue order.
        shuffled = pool.dup
        count.times do |index|
          selected = index + yield(shuffled.size - index)
          shuffled[index], shuffled[selected] = shuffled[selected], shuffled[index]
        end
        return pool & shuffled.first(count)
      end
      # The physical seed in older tables was interpreted through the letter.
      seed = random_value.to_i * 1_000_003 + round.to_i * 97 + pool.length
      shuffled = pool.dup
      (shuffled.length - 1).downto(1) do |index|
        seed = (seed * 1_103_515_245 + 12_345) & 0x7fffffff
        selected_index = seed % (index + 1)
        shuffled[index], shuffled[selected_index] = shuffled[selected_index], shuffled[index]
      end
      selected = shuffled.first(count)
      pool.select { |category| selected.include?(category) }
    end

    def valid_round_categories?(categories, options)
      values = categories.to_a
      pool = selected_category_pool(options)
      values.length == options["round_category_count"].to_i && values.uniq.length == values.length &&
        values.all? { |category| pool.include?(category) }
    end

    def encode_round_categories(categories)
      mask = categories.to_a.reduce(0) do |result, category|
        index = CATEGORY_INDEX[category.to_s]
        raise ArgumentError, "unknown category" if index == nil

        result | (1 << index)
      end
      raise ArgumentError, "empty category selection" if mask == 0

      "#{ROUND_CATEGORY_ENCODING_PREFIX}#{mask.to_s(36)}"
    end

    def decode_round_categories(value)
      text = value.to_s
      return text.split(".") if !text.start_with?(ROUND_CATEGORY_ENCODING_PREFIX)

      encoded = text.delete_prefix(ROUND_CATEGORY_ENCODING_PREFIX)
      return nil if !/\A[0-9a-z]+\z/.match?(encoded)

      mask = Integer(encoded, 36)
      return nil if mask <= 0 || mask >= (1 << CATEGORY_IDS.length)

      CATEGORY_IDS.each_with_index.filter_map do |category, index|
        category if (mask & (1 << index)) != 0
      end
    rescue ArgumentError
      nil
    end

    def round_category_ids(state)
      state[:round_categories].to_a
    end

    def parse_round(value, options)
      parts = value.to_s.split(",", -1)
      return nil if parts.length != 6 || !/\A[A-Z](?:\.[A-Z]){0,8}\z/.match?(parts[3])

      categories = decode_round_categories(parts[5])
      return nil if categories == nil
      if catalog_version?(category_pool_version(options))
        # The wire mask still uses historical bit positions. New rounds
        # assign separate letters in catalogue order, like server-seeded rounds.
        ordered = selected_category_pool(options) & categories
        return nil if ordered.length != categories.length
        categories = ordered
      end

      {
        attempt: Integer(parts[0], 10),
        round: Integer(parts[1], 10),
        judge_index: Integer(parts[2], 10),
        letter: parts[3].split('.').first,
        letters: parts[3].split('.'),
        deadline: Integer(parts[4], 10),
        categories: categories
      }
    rescue ArgumentError
      nil
    end

    def parse_seeded_round(state, event)
      parts = event['value'].to_s.split(',',-1)
      return nil unless parts.size == 4 && /\A[0-9]{1,10}\z/.match?(parts.last)
      round, attempt = state[:completed_rounds]+1, state[:attempt]+1
      seed = GameRoomServerRandom.text_seed_value(event, template:"#{attempt},#{round},n:{seed},#{parts.last}")
      return nil unless seed
      available = available_letters(state[:options],state[:used_letters])
      random = Random.new(seed.to_i(16))
      draw = random.rand(available.size)+1
      categories = draw_categories(state[:options],draw,round) { |size| random.rand(size) }
      letters = draw_round_letters(state[:options], categories, available[draw-1]) { |size| random.rand(size) }
      {attempt:attempt, round:round, judge_index:judge_index(state[:options],state[:players],round,state),
        letter:letters.first, letters:letters, deadline:parts.last.to_i, categories:categories}
    end

    def parse_score(value)
      parts = value.to_s.split(",", 2)
      return nil unless parts.length == 2 && /\A[0-9]+\z/.match?(parts[0])

      { player_index: Integer(parts[0], 10), points: Integer(parts[1], 10) }
    rescue ArgumentError
      nil
    end

    def category_label(category)
      label = CategoriesCatalog.label(category.to_s)
      return label if label

      case category.to_s
      when "name" then _("Name")
      when "animal" then _("Animal")
      when "plant" then _("Plant")
      when "thing" then _("Thing")
      when "surname" then _("Surname")
      when "famous_person" then _("Famous person")
      when "sport" then _("Sport")
      when "building" then _("Building")
      when "book" then _("Book")
      when "song" then _("Song")
      when "invention" then _("Invention")
      when "chemical_element" then _("Chemical element")
      when "drink" then _("Drink")
      when "known_athlete" then _("Famous athlete")
      when "known_actor" then _("Famous actor")
      when "known_writer" then _("Famous writer")
      else category.to_s
      end
    end

    def category_set_label(set)
      case set.to_s
      when "easy" then _("easy category pool")
      when "medium" then _("medium category pool")
      when "hard" then _("hard category pool")
      when CATEGORY_SET_CUSTOM then _("custom category pool")
      else set.to_s
      end
    end

    def round_status_text(state)
      return _("The first round is being prepared.") if state[:round].to_i <= 0
      time = if state[:phase] == :answering && state[:deadline].to_i > 0
        _("%{seconds} seconds remaining") % { seconds: [state[:deadline] - GameRoomSessionClock.for_state(state).to_i, 0].max }
      else
        phase_label(state[:phase])
      end
      return "#{game_field_header(Replay.new(state: state), nil)}; #{time}." if state[:options]['separate_letters']
      _("Letter %{letter}; judge: %{judge}; %{status}.") % {
        letter: state[:letter],
        judge: participant_name(state[:judge]),
        status: time
      }
    end

    def letter_and_judge_text(state)
      return _("The first round is being prepared.") if state[:round].to_i <= 0
      if state[:options]['separate_letters']
        return round_category_ids(state).map { |category| round_category_label(state, category) }.join("; ") +
          ". " + _("%{player} is the judge.") % { player: participant_name(state[:judge]) }
      end

      _("Letter %{letter}; judge: %{judge}.") % {
        letter: state[:letter],
        judge: participant_name(state[:judge])
      }
    end

    def remaining_time_text(state)
      return _("There is no time limit in this game.") if state[:deadline].to_i <= 0
      return _("The answer time has ended.") if state[:phase] != :answering

      _("%{seconds} seconds remaining.") % {
        seconds: [state[:deadline].to_i - GameRoomSessionClock.for_state(state).to_i, 0].max
      }
    end

    def scores_text(state, sorted: false)
      players = contestants(state[:players], state[:options])
      scores = players.to_h { |p| [p, player_hash_value(state[:scores], p).to_i] }
      players = score_announcement_order(players, scores) if sorted
      values = players.map do |player|
        _("%{player}: %{points}") % {
          player: participant_name(player),
          points: player_hash_value(state[:scores], player).to_i
        }
      end
      _("Scores: %{scores}.") % { scores: values.join("; ") }
    end

    def cycle_status_text(state)
      text = _("Round %{round}; completed rounds: %{completed}.") % {
        round: [state[:round].to_i, 1].max,
        completed: state[:completed_rounds]
      }
      if state[:final_end_round] != nil
        text += " " + _("The final cycle ends after round %{round}.") % { round: state[:final_end_round] }
      end
      text
    end

    def status_text(state, viewer)
      return interruption_message if state[:phase] == :interrupted
      return result_text(Replay.new(state: state)) || scores_text(state) if state[:phase] == :finished
      return _("Preparing round %{round}.") % { round: state[:completed_rounds] + 1 } if [:setup, :round_complete].include?(state[:phase])

      round_status_text(state)
    end

    def phase_label(phase)
      case phase
      when :revealing then _("revealing answers")
      when :review then _("reviewing answers")
      when :round_complete then _("round completed")
      when :finished then _("game finished")
      else _("answering")
      end
    end

    def score_leaders(state, candidates)
      maximum = candidates.map { |player| player_hash_value(state[:scores], player).to_i }.max.to_i
      candidates.select { |player| player_hash_value(state[:scores], player).to_i == maximum }
    end

    def required_decision_key(replay, viewer)
      return nil if replay == nil || replay.finished?
      state = replay.state
      if state[:phase] == :answering
        return nil unless includes_player?(state[:active_players], viewer) && !player_hash_key?(state[:commitments], viewer)
        return [:answering, round_id(state)]
      end
      super
    end
    public :required_decision_key

    def current_actor(state)
      return state[:judge] if state[:phase] == :review

      nil
    end

    def round_id(state)
      "round-#{state[:round]}-attempt-#{state[:attempt]}"
    end

    def history_entry(event_id, text, actor, kind)
      HistoryEntry.new(
        key: "#{kind}:#{event_id}:#{text.hash}",
        text: text,
        event_id: event_id,
        actor: actor,
        kind: kind
      )
    end

    def surface_action(kind, action, payload = {})
      GameSurfaces::Action.new(kind: kind, name: action, payload: payload)
    end

    def owner?(players, actor)
      players.first != nil && same_user?(players.first, actor)
    end

    def includes_player?(players, actor)
      players.to_a.any? { |player| same_user?(player, actor) }
    end

    def canonical_player(players, actor)
      players.find { |player| same_user?(player, actor) } || actor.to_s
    end

    def player_hash_key?(hash, actor)
      hash.keys.any? { |player| same_user?(player, actor) }
    end

    def player_hash_value(hash, actor)
      key = hash.keys.find { |player| same_user?(player, actor) }
      key == nil ? nil : hash[key]
    end

    def normalize_answer(answer)
      answer.to_s.strip.downcase.gsub(/\s+/, " ")
    end

    def normalize_review_decision(decision, item)
      if decision.to_s == "correct"
        return item != nil && item[:players].length > 1 ? "duplicate" : "unique"
      end

      decision.to_s
    end


  end
end

require_relative 'categories/reduction'
require_relative 'categories/membership'
require_relative 'categories/round_letters'

require_relative 'generated/rulebooks/categories'
