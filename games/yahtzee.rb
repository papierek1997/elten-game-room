require_relative "base"
require_relative "score_sheet_results"
require_relative "public_event_replay"
require_relative "../lib/game_bots"
require_relative "../lib/five_dice_planner"
require_relative "../lib/five_dice_upper_bonus"
require_relative "../lib/five_dice_sounds"
require_relative "../lib/server_random"

require_relative "../lib/game_room_localization"

module GameRoomGames
  using GameRoomLocalization::Translations
  class Yahtzee < Base
    include ScoreSheetResults
    include PublicEventReplay
    def player_spatial_audio?; true; end
    def round_timing_event_ids(replay, repository:)
      successive_round_timing_event_ids(replay, [:round_result])
    end
    GameRoomServerRandom.register('yahtzee', ['roll'])
    STANDARD_CATEGORIES = %w[
      ones twos threes fours fives sixes three_kind four_kind full_house
      small_straight large_straight yahtzee chance
    ].freeze
    EXTRA_CATEGORIES = %w[pair two_pairs misery].freeze
    YAHTZEE_SCORES = {
      'pair' => 30, 'two_pairs' => 30, 'three_kind' => 40, 'four_kind' => 40,
      'full_house' => 40, 'small_straight' => 40, 'large_straight' => 40,
      'chance' => 40, 'misery' => 40, 'yahtzee' => 50
    }.freeze
    # Category text follows the viewer's current language, not the language
    # active when this shared class was first loaded.
    def category_label(category)
      case category.to_s
      when "ones" then _("Ones")
      when "twos" then _("Twos")
      when "threes" then _("Threes")
      when "fours" then _("Fours")
      when "fives" then _("Fives")
      when "sixes" then _("Sixes")
      when "three_kind" then _("Three of a kind")
      when "four_kind" then _("Four of a kind")
      when "full_house" then _("Full house")
      when "small_straight" then _("Small straight")
      when "large_straight" then _("Large straight")
      when "yahtzee" then _("Yahtzee")
      when "chance" then _("Chance")
      when "pair" then _("One pair")
      when "two_pairs" then _("Two pairs")
      when "misery" then _("Misery")
      else raise KeyError, "Unknown score category: #{category}"
      end
    end

    def event_sound_cues(event:, before_replay:, after_replay:, history:, viewer:, random_variant:)
      action = event["action"].to_s
      return GameRoomFiveDiceSounds.roll(after_replay&.state&.[](:dice)) if action == "roll"
      if action == "score"
        score = history.find { |entry| entry.kind == :score }
        bonus = history.any? { |entry| entry.key.to_s.start_with?('upper_bonus:') }
        return GameRoomFiveDiceSounds.score(effect: bonus ? :bonus : nil,
          zero: score&.value == 0 && event['value'] != 'misery')
      end
    end

    def id
      "yahtzee"
    end

    def name
      _("Yahtzee")
    end

    def short_description
      _("Roll five dice and choose how to score them, remembering that each category can only be used once.")
    end

    def minimum_players
      2
    end

    def maximum_players
      8
    end

    def session_history_capacity(options)
      # 8 seats x 8 sheets x 16 categories x (3 rolls + a score) fills
      # all 4096 entries even before the initial game event.
      32_768 if normalize_options(options).fetch("matches", 1).to_i >= 8
    end

    def supports_bots?
      true
    end

    def bot_strategy
      @bot_strategy ||= GameRoomBots::HeuristicStrategy.new
    end

    def rule_sections
      generated_rule_sections
    end

    def option_definitions
      [
        OptionDefinition.new(key: "matches", label: _("Number of matches"), kind: :integer, default: 1),
        OptionDefinition.new(key: "extra_categories", label: _("Pair, two pairs and misery"), kind: :boolean, default: true),
        OptionDefinition.new(key: "upper_bonus", label: _("35-point bonus for Ones through Sixes"), kind: :boolean, default: true)
      ]
    end

    def options_error(options, player_count: nil)
      matches = normalize_options(options)["matches"].to_i
      return _("The number of matches must be from 1 to 10.") if !matches.between?(1, 10)

      nil
    end

    def options_summary(options)
      values = normalize_options(options)
      _("%{matches} matches; extra categories: %{extra}") % {
        matches: values["matches"], extra: yes_no(values["extra_categories"])
      }
    end

    def public_replay_cache_minimum; 64; end

    def reduce_public_events(state, events, repository, session, _seen, history)
      events.each_with_index do |event, index|
        break if state[:winner] != nil || state[:draw]
        actor = repository.actor_of(event, session)
        if event['action'] == 'tournament_elimination'
          yield(event, index) if apply_tournament_elimination(state, event, repository, history)
          next
        end
        next if !same_user?(actor, state[:current_player])

        applied = case event["action"].to_s
        when "roll" then apply_roll(state, event, actor, repository, history)
        when "score" then apply_score(state, event, actor, repository, history)
        else false
        end
        yield(event, index) if applied
      end
    end

    def public_replay_result(state, accepted, history)
      Replay.new(
        board: nil, players: state[:players], current_player: state[:current_player], winner: state[:winner],
        draw: state[:draw], accepted_events: accepted, history: history, state: state
      )
    end
    private :public_replay_cache_minimum, :reduce_public_events, :public_replay_result

    def active_actors(replay)
      replay.current_player == nil ? [] : [replay.current_player]
    end

    def legal_actions(replay, actor, context: nil)
      state = replay.state
      return [] if replay.finished? || !same_user?(state[:current_player], actor)
      if state[:turn_rolls].to_i == 0
        return [{ "kind" => "dice", "action" => "roll", "die_ids" => "d0,d1,d2,d3,d4" }]
      end

      actions = available_scoring_categories(state, actor).map do |category|
        { "kind" => "dice", "action" => "score", "category" => category }
      end
      if state[:turn_rolls].to_i < 3
        1.upto(31) do |mask|
          ids = 5.times.select { |index| (mask & (1 << index)) != 0 }.map { |index| "d#{index}" }
          actions << { "kind" => "dice", "action" => "roll", "die_ids" => ids.join(",") }
        end
      end
      actions
    end

    def action_for(selection, replay, actor, context: nil)
      state = replay.state
      return [:finished, nil] if replay.finished?
      return [:not_your_turn, nil] if !same_user?(state[:current_player], actor)

      action = selection["action"].to_s
      case action
      when "roll"
        return [:roll_limit, nil] if state[:turn_rolls].to_i >= 3
        return [:invalid, nil] if context == nil || context.random_source == nil
        indices = if state[:turn_rolls].to_i == 0
          (0...5).to_a
        else
          parse_die_ids(selection["die_ids"])
        end
        return [:choose_dice, nil] if indices.empty?
        if context.server_random
          kept = state[:dice].each_with_index.filter_map { |value, index| value unless indices.include?(index) }
          return [:ok, ActionPlan.new(events: [GameRoomServerRandom.command(action: 'roll',
            count: indices.length, sides: 6, keep: kept, sort: true)])]
        end
        dice = state[:dice].dup
        values = context.random_source.roll(count: indices.length, sides: 6).values
        return [:invalid, nil] if values.length != indices.length
        indices.each_with_index { |die_index, value_index| dice[die_index] = values[value_index].to_i }
        dice.sort!
        [:ok, event_plan("roll", dice.join(","))]
      when "score"
        return [:roll_first, nil] if state[:turn_rolls].to_i == 0
        category = selection["category"].to_s
        return [:category_used, nil] if !available_scoring_categories(state, actor).include?(category)
        [:ok, event_plan("score", category)]
      else
        [:invalid, nil]
      end
    end

    # Some score sheets finish on the last recorded row without a separate
    # result event. Include that outcome in the history and its text export
    # without changing the saved log or announcing it a second time.
    def history_entries_for_display(replay, viewer, surface_state: {})
      entries = super
      return entries unless replay.finished? && entries.last && entries.last.kind != :result

      entries + [finished_result_history(entries.last.event_id, score_sheet_winners(replay), replay.players)]
    end

    def surface_spec(replay, viewer)
      state = replay.state
      if replay.finished? || !same_user?(state[:current_player], viewer)
        label = replay.finished? ? result_text(replay) : current_turn_shortcut_text(replay, viewer)
        return GameSurfaces::PawnTrackSpec.new(
          id: "yahtzee_status", header: name,
          items: [GameSurfaces::PawnTrackItem.new(id: "status", label: label)],
          empty_label: label
        )
      end

      categories = state[:turn_rolls].to_i > 0 ? available_scoring_categories(state, viewer).map do |category|
        points = score_category(category, state[:dice], state, viewer)
        GameSurfaces::ScoreChoice.new(
          id: category,
          label: _("%{category}: %{points} points") % { category: category_label(category), points: points },
          value: category
        )
      end : []
      dice = state[:dice].each_with_index.map do |value, index|
        GameSurfaces::Die.new(id: "d#{index}", value: value, sides: 6, held: true, enabled: true)
      end
      GameSurfaces::RollAndScoreSpec.new(
        id: "yahtzee_dice",
        header: name,
        dice: dice,
        categories: categories,
        can_roll: state[:turn_rolls].to_i < 3,
        force_categories: state[:turn_rolls].to_i >= 3,
        empty_label: _("No categories remain"),
        roll_number: state[:turn_rolls].to_i
      )
    end

    def game_view_spec(replay, viewer)
      choosing = !replay.finished? && same_user?(replay.current_player, viewer) &&
        replay.state[:turn_rolls].to_i >= 3
      key = choosing ? [id, 'score', viewer.to_s.downcase, replay.accepted_events.to_a.size] : nil
      GameRoomLayout::ViewSpec.new(surface: surface_spec(replay, viewer), decision_focus_key: key)
    end

    def participant_scores(replay)
      state = replay.state
      state[:players].to_h { |player| [player, total_score(state, player)] }
    end

    def tournament_placement_result(replay, options:)
      result = super
      active = tournament_active_players(replay, options: options)
      totals = replay.state.fetch(:totals)
      # The historical scalar replay calls every shared maximum a draw.
      # New bindings retain the actual winning subset; the shared exporter
      # recognizes a full-roster tie without changing old game/results data.
      result.merge(winners: score_sheet_leaders(active, totals), draw: false)
    end

    def tournament_placement_scores(replay, options:)
      {scores: tournament_public_unit_scores(replay, options: options), order: 'higher'}
    end

    def tournament_forfeit_continuation(replay, losing_unit:, options:)
      return {'status'=>'unsupported'} if replay.finished?
      active = tournament_remaining_players(replay.state)
      return {'status'=>'unsupported'} unless active.any? { |player| same_user?(player, losing_unit) }

      {'status'=>active.length > 2 ? 'continue' : 'cannot_continue'}
    end

    def custom_game_shortcuts(replay, viewer)
      selectable = !replay.finished? && same_user?(viewer, replay.current_player) && replay.state[:turn_rolls].between?(1, 2)
      shortcuts = selectable ? dice_selection_shortcuts : []
      owner = player_key(replay.state, viewer)
      if owner
        shortcuts << browse_shortcut(key: "v", label: _("view your score sheet"), prompt: score_sheet_title(replay.state,owner), choices: score_sheet_choices(replay.state,owner))
      end
      others = replay.players.reject { |player| same_user?(player,viewer) }
      unless others.empty?
        choices = others.length == 1 ? score_sheet_choices(replay.state,others.first) : others.map do |player|
          page = browse_shortcut(key: "v", modifiers: [:shift], label: participant_name(player),
            prompt: score_sheet_title(replay.state, player), choices: score_sheet_choices(replay.state, player))
          ShortcutChoice.new(label: participant_name(player), value: page)
        end
        shortcuts << browse_shortcut(key: "v", modifiers: [:shift], label: _("view another player's score sheet"),
          prompt: others.length == 1 ? score_sheet_title(replay.state,others.first) : _("Choose a player's score sheet"), choices: choices)
      end
      shortcuts << if selectable
        surface_shortcut(key: "space", label: _("read the dice and their selection state"), command: "announce_dice")
      else
        announcement_shortcut(key: "space", label: _("read the dice"), message: dice_text(replay.state))
      end
      shortcuts << announcement_shortcut(key: "s", label: _("read the scores"), message: scores_text(replay.state, sorted: true))
    end

    def dice_selection_shortcuts
      (1..6).flat_map do |value|
        [surface_shortcut(key: value.to_s, label: _("select another die showing %{value}") % { value: value },
           command: "select_die", payload: { "value" => value }),
         surface_shortcut(key: value.to_s, modifiers: [:shift], label: _("keep another die showing %{value}") % { value: value },
           command: "unselect_die", payload: { "value" => value })]
      end
    end

    def shortcut_features; super + [:last_roll]; end
    def shortcut_feature_data(feature, replay, viewer)
      return super unless feature == :last_roll
      { message: dice_text(replay.state) }
    end

    def score_sheet_title(state,player)
      _("%{player}'s score sheet, match %{match}") % { player: participant_name(player), match: state[:match] }
    end
    def score_sheet_choices(state,player)
      sheet = state[:sheets].fetch(player)
      labels = categories(state).map do |category|
        value = sheet.key?(category) ? sheet[category].to_s : _("not filled")
        "#{category_label(category)}: #{value}"
      end
      if state[:options]["upper_bonus"]
        upper = %w[ones twos threes fours fives sixes].sum { |c| sheet[c].to_i }
        labels << (_("Ones through Sixes: %{points} of 63.") % { points: upper })
        labels << (_("Bonus for Ones through Sixes: %{points}.") % { points: upper >= 63 ? 35 : 0 })
      end
      labels << (_("This sheet: %{points}.") % { points: sheet_total(state,player) })
      labels << (_("Total across matches: %{points}.") % { points: total_score(state,player) })
      labels.map { |label| ShortcutChoice.new(label: label,value: nil) }
    end

    def bot_observation(replay, actor)
      state = replay.state
      {
        "players" => state[:players], "current_player" => state[:current_player],
        "dice" => state[:dice], "turn_rolls" => state[:turn_rolls],
        "own_sheet" => state[:sheets][player_key(state, actor)],
        "totals" => state[:totals], "match" => state[:match], "winner" => state[:winner]
      }
    end

    def bot_action_score(replay, actor, action, context: nil)
      state = replay.state
      tail = bot_tail_value(state, actor, action)
      return tail unless tail.nil?
      if action["action"] == "score"
        return 1_000_000.0 if bot_wins_by_scoring?(state, actor, action["category"])
        return bot_category_value(action["category"], state[:dice], state, actor)
      end
      return 10_000.0 if state[:turn_rolls].zero?

      rerolled = parse_die_ids(action["die_ids"])
      kept = state[:dice].each_with_index.filter_map { |value, index| value if !rerolled.include?(index) }
      # All 6^n outcomes are represented by a small memoized tree of sorted
      # multisets. This evaluates the remaining rolls without sampling or
      # inspecting any other player's future dice.
      key = [state[:sheets][actor], state[:options], state[:turn_rolls]].inspect
      if @dice_plan_key != key
        @dice_plan_key = key
        @dice_planner = GameRoomFiveDicePlanner.new do |dice, _roll_number|
          simulated = state.merge(dice: dice)
          available_scoring_categories(simulated, actor).map { |category| bot_category_value(category, dice, simulated, actor) }.max
        end
      end
      @dice_planner.roll_value(kept.sort, 3 - state[:turn_rolls]) - 0.0001
    end

    def move_error(status)
      case status
      when :roll_limit then _("You have already used all three rolls.")
      when :choose_dice then _("Select at least one die to reroll, or open the scoring categories.")
      when :roll_first then _("Roll the dice before choosing a category.")
      when :category_used then _("That scoring category has already been used.")
      else super
      end
    end

    def describe_event(event, repository, replay, viewer)
      id = repository.event_id(event).to_i
      messages = GameRoomSnapshot.history_for_event(replay.history, id).map(&:text)
      messages.empty? ? nil : messages
    end

    private

    def bot_tail_position(state, _actor); state; end
    def bot_tail_slots(position, actor); unused_categories(position,actor).size; end
    def bot_tail_identity(position, actor)
      Marshal.dump([position[:sheets][actor],position[:options],position[:totals],position[:match]])
    end
    def bot_tail_choices(position, actor, _dice, _rolls); unused_categories(position,actor); end
    def bot_tail_record(position, actor, category, dice, _rolls)
      return nil unless unused_categories(position,actor).include?(category)
      sheet = position[:sheets][actor].merge(category=>score_category(category,dice,position,actor))
      position.merge(sheets:position[:sheets].merge(actor=>sheet))
    end
    def bot_tail_total(position, actor); total_score(position,actor); end
    def bot_tail_target(state, actor)
      return nil unless state[:match].to_i >= state[:options]['matches'].to_i
      rivals = tournament_remaining_players(state) - [actor]
      return nil unless rivals.all? { |p|unused_categories(state,p).empty? }
      rivals.map { |p|total_score(state,p) }.max
    end

    def initial_state(players, options)
      {
        players: players, options: options, match: 1, current_player: players.first,
        dice: Array.new(5), turn_rolls: 0,
        sheets: new_sheets(players), totals: players.to_h { |player| [player, 0] },
        winner: nil, draw: false
      }
    end

    def apply_roll(state, event, actor, repository, history)
      return false if state[:turn_rolls].to_i >= 3
      if (request = event['__server_random'])
        return false unless GameRoomServerRandom.valid_request?(request)
        kept = request['keep']
        return false unless GameRoomServerRandom.valid_dice_event?(event,
          count: 5 - kept.length, sides: 6, keep: kept, sort: true)
        return false if state[:turn_rolls].zero? && !kept.empty?
        remaining = state[:dice].dup
        return false unless kept.all? do |value|
          index = remaining.index(value)
          index && remaining.delete_at(index)
        end
      end
      dice = event["value"].to_s.split(",").map { |value| Integer(value, 10) }
      return false if dice.length != 5 || dice.any? { |value| !value.between?(1, 6) } || dice != dice.sort

      state[:dice] = dice
      state[:turn_rolls] += 1
      id = repository.event_id(event)
      history << HistoryEntry.new(
        key: "roll:#{id}", text: _("%{player} rolled %{dice}.") % {
          player: participant_name(actor), dice: dice.join(" ")
        }, event_id: id, actor: actor, kind: :roll
      )
      true
    rescue ArgumentError
      false
    end

    def apply_score(state, event, actor, repository, history)
      category = event["value"].to_s
      player = player_key(state, actor)
      return false if state[:turn_rolls].zero? || !available_scoring_categories(state, player).include?(category)
      upper_before = %w[ones twos threes fours fives sixes].sum { |key| state[:sheets][player][key].to_i }
      points = score_category(category, state[:dice], state, player)
      state[:sheets][player][category] = points
      id = repository.event_id(event)
      history << HistoryEntry.new(
        key: "score:#{id}", text: _("%{player} scored %{points} in %{category}.") % {
          player: participant_name(player), points: points, category: category_label(category)
        }, event_id: id, actor: player, kind: :score, value: points
      )
      upper_after = %w[ones twos threes fours fives sixes].sum { |key| state[:sheets][player][key].to_i }
      if state[:options]["upper_bonus"] && upper_before < 63 && upper_after >= 63
        history << HistoryEntry.new(key: "upper_bonus:#{id}", text: _("%{player} receives 35 bonus points for Ones through Sixes.") % { player: participant_name(player) }, event_id: id, actor: player, kind: :game)
      end
      state[:dice] = Array.new(5)
      state[:turn_rolls] = 0
      finish_or_advance(state, id, history)
      true
    end

    def finish_or_advance(state, event_id, history)
      active = tournament_remaining_players(state)
      current = player_index(state[:players], state[:current_player])
      state[:current_player] = state[:players].rotate(current + 1).find { |player| active.include?(player) }
      return if active.any? { |player| state[:sheets].fetch(player).length < categories(state).length }

      state[:players].each do |player|
        state[:totals][player] += sheet_total(state, player)
      end
      state[:sheet_counted] = true
      history << HistoryEntry.new(
        key: "match:#{event_id}", text: match_summary(state), event_id: event_id,
        actor: "", kind: :round_result
      )
      if state[:match].to_i >= state[:options]["matches"].to_i
        winners = score_sheet_leaders(active, state[:totals])
        state[:winner] = winners.one? ? winners.first : nil
        state[:draw] = winners.length > 1
        history << finished_result_history(event_id, winners, state[:players])
      else
        state[:match] += 1
        state[:sheets] = new_sheets(state[:players])
        state[:sheet_counted] = false
        first = (state[:match] - 1) % state[:players].length
        state[:current_player] = state[:players].rotate(first).find { |player| active.include?(player) }
      end
    end

    def apply_tournament_elimination(state, event, repository, history)
      departed = tournament_elimination_players(event, players:state[:players])
      active = tournament_remaining_players(state)
      return false unless departed && (departed - active).empty? && (active - departed).length >= 2

      (state[:tournament_eliminations] ||= []) << departed
      if departed.include?(state[:current_player])
        state[:dice] = Array.new(5)
        state[:turn_rolls] = 0
        finish_or_advance(state, repository.event_id(event), history)
      end
      true
    end

    def categories(state)
      state[:options]["extra_categories"] ? STANDARD_CATEGORIES + EXTRA_CATEGORIES : STANDARD_CATEGORIES
    end

    def unused_categories(state, actor)
      player = player_key(state, actor)
      return [] if player == nil
      categories(state) - state[:sheets][player].keys
    end

    def available_scoring_categories(state, actor)
      unused_categories(state, actor)
    end

    def score_entry_column_label(label, column:, columns:)
      _("%{label}, column %{column} of %{columns}") % {
        label: GameRoomContent.utf8(label), column: column, columns: columns
      }
    end

    def score_category(category, dice, state, actor)
      values = dice.to_a.map(&:to_i)
      counts = values.tally
      face = %w[ones twos threes fours fives sixes].index(category.to_s)
      return values.count(face + 1) * (face + 1) if face != nil
      if values.length == 5 && counts.values == [5]
        return YAHTZEE_SCORES.fetch(category.to_s, 0)
      end
      case category.to_s
      when "three_kind" then counts.values.max.to_i >= 3 ? values.sum : 0
      when "four_kind" then counts.values.max.to_i >= 4 ? [15, values.sum].max : 0
      when "full_house" then counts.values.sort == [2, 3] ? [25, values.sum].max : 0
      when "small_straight" then straight_length(values) >= 4 ? 30 : 0
      when "large_straight" then straight_length(values) >= 5 ? 40 : 0
      when "yahtzee" then counts.values.max.to_i == 5 ? 50 : 0
      when "chance" then values.sum
      when "pair" then counts.values.any? { |count| count >= 2 } ? values.sum : 0
      when "two_pairs"
        pairs = counts.select { |_value, count| count >= 2 }.keys.max(2)
        pairs.length == 2 ? values.sum : 0
      when "misery" then 36 - values.sum
      else 0
      end
    end

    def straight_length(values)
      best = current = 1
      values.uniq.sort.each_cons(2) do |left, right|
        current = right == left + 1 ? current + 1 : 1
        best = [best, current].max
      end
      best
    end

    def sheet_total(state, player)
      sheet = state[:sheets][player]
      upper = %w[ones twos threes fours fives sixes].sum { |category| sheet[category].to_i }
      bonus = state[:options]["upper_bonus"] && upper >= 63 ? 35 : 0
      sheet.values.sum + bonus
    end

    def new_sheets(players)
      players.to_h { |player| [player, {}] }
    end

    def player_key(state, actor)
      state[:players].find { |player| same_user?(player, actor) }
    end

    def parse_die_ids(value)
      value.to_s.split(",").filter_map do |id|
        match = /\Ad([0-4])\z/.match(id)
        match == nil ? nil : match[1].to_i
      end.uniq
    end

    def dice_text(state)
      return _("The dice have not been rolled.") if state[:dice].any?(&:nil?)
      state[:dice].join(", ") + "."
    end

    def scores_text(state, sorted: false)
      players = sorted ? score_announcement_order(state[:players], state[:players].to_h { |p| [p, total_score(state, p)] }) : state[:players]
      players.map do |player|
        _("%{player}: %{score}") % { player: participant_name(player), score: total_score(state, player) }
      end.join("; ")
    end

    def total_score(state, player)
      state[:totals][player].to_i + (state[:sheet_counted] ? 0 : sheet_total(state, player))
    end

    def bot_category_value(category, dice, state, actor)
      points = score_category(category, dice, state, actor).to_f
      # Reserve flexible/high-value boxes instead of cashing every mediocre
      # roll immediately. Upper-section progress also has value before 63.
      upper = %w[ones twos threes fours fives sixes]
      face = upper.index(category)
      targets = { "three_kind" => 20, "four_kind" => 15, "full_house" => 20,
        "small_straight" => 25, "large_straight" => 23, "yahtzee" => 12,
        "chance" => 22, "pair" => 22, "two_pairs" => 20, "misery" => 24 }
      reserve = face ? (face + 1) * 3 : targets.fetch(category, 0)
      reserve = 0 if unused_categories(state, actor).length == 1
      value = points - reserve
      value += bot_upper_bonus_delta(upper, face, points, state, actor) if state[:options]["upper_bonus"]
      value
    end

    def bot_upper_bonus_delta(upper, face, points, state, actor)
      previous = upper.sum { |name| state[:sheets][actor][name].to_i }
      remaining = upper.each_index.select { |index| !state[:sheets][actor].key?(upper[index]) }
      needed = 63 - previous
      return 0.0 if needed <= 0 || remaining.sum { |index| (index + 1) * 5 } < needed

      if remaining.size <= 2
        flexible = unused_categories(state, actor).count { |name| !upper.include?(name) }
        @upper_retry_model ||= GameRoomFiveDiceUpperBonus.new
        before = @upper_retry_model.probability(remaining, needed, flexible)
        after = if face
          @upper_retry_model.probability(remaining - [face], needed - points.to_i, flexible)
        else
          @upper_retry_model.probability(remaining, needed, flexible - 1)
        end
      elsif face
        before = bot_upper_bonus_probability(remaining, needed)
        after = bot_upper_bonus_probability(remaining - [face], needed - points.to_i)
      else
        return 0.0
      end
      35.0 * (after - before)
    end

    def bot_upper_bonus_probability(faces, needed)
      return 1.0 if needed <= 0
      return 0.0 if faces.sum { |face| (face + 1) * 5 } < needed
      @upper_probabilities ||= {}
      probability_key = [faces, needed]
      return @upper_probabilities[probability_key] if @upper_probabilities.key?(probability_key)
      # Model each future upper box as five dice kept for that face through
      # three rolls. This is an explicit approximation, not knowledge of rolls.
      @upper_distributions ||= { [] => { 0 => 1.0 } }
      unless @upper_distributions.key?(faces)
        count_weights = GameRoomFiveDicePlanner::TARGET_COUNTS
        distribution = { 0 => 1.0 }
        faces.each do |face|
          next_distribution = Hash.new(0.0)
          distribution.each do |points, chance|
            count_weights.each_with_index { |weight, k| next_distribution[points + k * (face + 1)] += chance * weight }
          end
          distribution = next_distribution
        end
        @upper_distributions[faces.dup] = distribution
      end
      @upper_probabilities[[faces.dup, needed]] = @upper_distributions[faces].sum { |points, probability| points >= needed ? probability : 0.0 }
    end

    def bot_wins_by_scoring?(state, actor, category)
      player = player_key(state, actor)
      return false if state[:match].to_i < state[:options]["matches"].to_i
      return false unless unused_categories(state, player) == [category]
      others = tournament_remaining_players(state) - [player]
      return false unless others.all? { |other| unused_categories(state, other).empty? }

      sheet = state[:sheets][player].merge(category => score_category(category, state[:dice], state, player))
      after = state.merge(sheets: state[:sheets].merge(player => sheet))
      others.all? { |other| total_score(after, player) > total_score(state, other) }
    end

    def match_summary(state)
      _("Match %{match} finished. %{scores}.") % { match: state[:match], scores: scores_text(state) }
    end

    def yes_no(value)
      value ? _("yes") : _("no")
    end
  end
end

require_relative 'five_dice_tail'
GameRoomGames::Yahtzee.include(GameRoomGames::FiveDiceTail)
require_relative 'generated/rulebooks/yahtzee'
