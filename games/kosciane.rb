require_relative "yahtzee"
require_relative "kosciane_support/five_dice_match"
require_relative "kosciane_support/school_strategy"

module GameRoomGames
  using GameRoomLocalization::Translations

  class Kosciane < Yahtzee
    GameRoomServerRandom.register("kosciane", ["roll"])
    LABEL_KEYS = {triple: "three_kind", four: "four_kind", poker: "yahtzee"}.freeze

    def id; "kosciane"; end
    def name; _("Dice General"); end
    def short_description; _("Roll five dice and fill rows and columns to earn bonuses."); end
    def supports_bots?; true; end
    def event_sound_cues(event:, history:, **arguments)
      return super unless event["action"] == "score"

      score = history.find { |entry| entry.kind == :score }
      GameRoomFiveDiceSounds.score(recording: score&.value, zero: event['value'].to_s.start_with?('cross:'))
    end
    def tournament_capabilities(options: {}); super.merge(player_counts: [].freeze).freeze; end
    def shortcut_features; []; end

    def rule_sections; generated_rule_sections; end

    def option_definitions
      [
        OptionDefinition.new(key: "columns", label: _("Score columns"), kind: :integer, default: 3),
        OptionDefinition.new(key: "parity", label: _("Even and odd"), kind: :boolean, default: false),
        OptionDefinition.new(key: "fixed", label: _("Fixed scores for combinations"), kind: :boolean, default: false),
        OptionDefinition.new(key: "double_first", label: _("Double the first roll score"), kind: :boolean, default: false),
        OptionDefinition.new(key: "strict_school", label: _("Zero scores in school prevent future bonuses"), kind: :boolean, default: false)
      ]
    end

    def options_error(options, player_count: nil)
      columns = normalize_options(options)["columns"]
      _("Choose from 1 to 6 score columns.") unless columns.is_a?(Integer) && columns.between?(1, 6)
    end

    def options_summary(options)
      columns = normalize_options(options)["columns"]
      n_("%{count} score column", "%{count} score columns", columns) % {count: columns}
    end

    def notification_option_keys(_options); ['columns']; end
    def notification_variant(options)
      columns = options['columns']
      return '' unless columns.is_a?(Integer) && columns.between?(1,6)
      options_summary(options)
    end

    def initial_state(players, options)
      match = FiveDiceMatch.new(players, **options.slice(*%w[columns parity fixed double_first strict_school]).transform_keys(&:to_sym))
      {players: players, match_model: match, options: options}
    end

    def reduce_public_events(state, events, repository, session, seen, history)
      match, options = state.values_at(:match_model, :options)
      events.each_with_index do |event, index|
        player = match.current_player
        break unless player
        key = repository.event_id(event)
        next if seen[key] || !same_user?(repository.actor_of(event, session), player)
        if event["action"] == "roll"
          roll_state = {turn_rolls: match.rolls, dice: match.dice}
          next unless apply_roll(roll_state, event, player, repository, history)
          match.roll(player, (0...5).to_a, roll_state[:dice])
        elsif event["action"] == "score"
          category, cross = decode_choice(match, event["value"])
          before_bonuses = match.bonuses(player)
          next unless category
          school = match.sheet_view(player).values_at(*(1..6))
          school_intact = school.none? { |row| row.include?(:cross) }
          doubled = options["double_first"] && match.rolls == 1 && !category.is_a?(Integer) && !cross
          next unless match.record(player, category, cross: cross)

          entries = recorded_score_history(match, player, category, cross, key, before_bonuses)
          score = entries.first
          effect = if school_intact && category.is_a?(Integer) && cross
            score.text = "#{GameRoomContent.utf8(score.text)} #{GameRoomContent.utf8(_("%{player} did not complete the school.") % {player: GameRoomContent.utf8(participant_name(player))})}"
            :failure
          elsif school_intact && category.is_a?(Integer) && match.sheet_view(player).values_at(*(1..6)).all? { |row| row.size == options["columns"] }
            score.text = "#{GameRoomContent.utf8(score.text)} #{GameRoomContent.utf8(_("%{player} completed the school.") % {player: GameRoomContent.utf8(participant_name(player))})}"
            :complete
          elsif entries.size > 1 && !cross
            :bonus
          elsif doubled
            :doubled
          end
          column = match.sheet_view(player).fetch(category).size
          score.value = GameRoomFiveDiceSounds.score(column: column, effect: effect)
          history.concat(entries)
        else
          next
        end
        seen[key] = true
        yield(event, index)
      end
    end

    def public_replay_result(state, accepted, history)
      players, match = state.values_at(:players, :match_model)
      winners = match.winners
      state.merge!(current_player: match.current_player, turn_rolls: match.rolls, dice: match.dice)
      Replay.new(players: players, current_player: match.current_player, winner: winners&.one? ? winners.first : nil,
        draw: winners && winners.length > 1, accepted_events: accepted, history: history, state: state)
    end
    private :initial_state, :reduce_public_events, :public_replay_result

    def bot_observation(replay, actor)
      match = replay.state[:match_model]
      {"dice" => match.dice, "rolls" => match.rolls, "own_sheet" => match.sheet(actor)}
    end

    def bot_action_score(replay, actor, action, context: nil)
      tail = bot_tail_value(replay.state, actor, action)
      return tail unless tail.nil?
      match = replay.state[:match_model]
      if action["action"] == "score"
        category, cross = decode_choice(match, action["category"])
        return cross_value(match, actor, category) if cross
        return category_value(match, category, match.dice, match.rolls)
      end
      return 100.0 if match.rolls.zero?

      indices = parse_die_ids(action["die_ids"])
      kept = match.dice.each_with_index.filter_map { |face, index| face unless indices.include?(index) }
      key = planning_key_for(match)
      entry = @score_plan
      unless entry && entry[0] == key
        model = Marshal.load(Marshal.dump(match))
        school = school_strategy(model, key)
        open = model.sheet_view(actor).select { |_category, row| row.size < replay.state[:options]["columns"] }.keys
        planner = GameRoomFiveDicePlanner.new do |dice, rolls|
          open.filter_map do |category|
            category_value(model, category, dice, rolls, school: school) || (cross_value(model, actor, category) if rolls == 3)
          end.max
        end
        entry = @score_plan = [key, planner]
      end
      entry[1].roll_value(kept.sort, 3 - match.rolls) - 0.0001
    end


    def available_scoring_categories(state, actor)
      match = state[:match_model]
      return [] unless match.rolls.positive? && same_user?(actor, match.current_player)
      open_rows = match.sheet_view(match.current_player)
      match.categories.flat_map do |category|
        next [] if open_rows[category].size >= state[:options]["columns"]
        choices = []
        choices << category.to_s if match.preview(category)
        choices << "cross:#{category}" if match.rolls == 3
        choices
      end
    end

    def unavailable_score_message(match)
      return unless match.rolls.between?(1, 2) && match.categories.none? { |category| match.preview(category) }
      _("No scoring combination. Select dice to reroll.")
    end
    private :unavailable_score_message

    def surface_spec(replay, viewer)
      match = replay.state[:match_model]
      return super unless same_user?(replay.current_player, viewer) && !replay.finished?
      return score_grid(replay.state, match.current_player, writable: true) if match.rolls == 3
      GameSurfaces::RollAndScoreSpec.new(id: id, header: name, categories: [],
        score_unavailable: unavailable_score_message(match),
        dice: match.dice.each_with_index.map { |face, index| GameSurfaces::Die.new(id: "d#{index}", value: face, sides: 6, held: true, enabled: true) },
        can_roll: match.rolls < 3, force_categories: match.rolls == 3,
        empty_label: _("Roll the dice first"), roll_number: match.rolls, score_grid: true)
    end

    def surface_action_shortcut(selection, replay, viewer)
      if selection["kind"] == "dice" && selection["action"] == "open_score_grid"
        return custom_game_shortcuts(replay, viewer).find { |shortcut| shortcut.key == "b" }
      end
      super
    end

    def custom_game_shortcuts(replay, viewer)
      shortcuts = super
      state = replay.state
      owner = player_key(state, viewer)
      if owner
        shortcuts << category_browser(state, owner)
        writable = !replay.finished? && same_user?(owner, replay.current_player) && state[:turn_rolls].positive?
        hint = unavailable_score_message(state[:match_model]) if writable
        if hint
          shortcuts << announcement_shortcut(key: "b", label: _("Open the score sheet"), message: hint)
        else
          shortcuts << GameShortcut.new(key: "b", kind: :grid_preview, label: _("Open the score sheet"),
            default_value: score_grid(state, owner, writable: writable))
        end
      end
      others = replay.players.reject { |player| same_user?(player, viewer) }
      if others.one?
        shortcuts << category_browser(state, others.first, other: true)
      elsif !others.empty?
        choices = others.map do |player|
          ShortcutChoice.new(label: participant_name(player), value: category_browser(state, player, other: true))
        end
        shortcuts << browse_shortcut(key: 'f', modifiers: [:shift], label: _("View another player's categories"),
          prompt: _("Choose a player"), choices: choices)
      end
      shortcuts << announcement_shortcut(key: "d", label: _("read the dice"), message: dice_text(state))
      entries = replay.players.map do |player|
        match = state[:match_model]
        "#{participant_name(player)}: #{match.total(player) - match.bonuses(player).values.sum}"
      end
      shortcuts << GameShortcut.new(key: "s", modifiers: [:shift], kind: :announcement,
        label: _("read the sum of recorded scores"), message: entries.join("\n"))
    end

    def score_grid(state, player, writable:)
      match = state[:match_model]
      columns = state[:options]["columns"]
      bonuses = match.bonuses(player)
      choices = writable ? available_scoring_categories(state, player) : match.categories
      # Keep the protocol's failed-result marker and bonus rules, but offer
      # only one row per category: its score, or zero if no score is possible.
      choices = choices.reject do |choice|
        category, cross = decode_choice(match, choice)
        cross && match.preview(category)
      end if writable
      sheet = match.sheet_view(player)
      rows = choices.map do |choice|
        category, cross = writable ? decode_choice(match, choice) : [choice, false]
        entries = sheet.fetch(category)
        label = category_label(category)
        if writable
          points = cross ? 0 : match.preview(category).first
          label = _("%{category}: record %{points}") % {category: label, points: points}
          label = score_entry_column_label(label, column: entries.size + 1, columns: columns)
        end
        total = entries.grep(Integer).sum
        reserve = category.is_a?(Integer) ? (_("Reserve: %{count}") % {count: match.reserve(player, category)}) : ""
        [label, *Array.new(columns) { |index| cell_label(entries[index]) }, _("Total: %{points}") % {points: total},
          _("Bonus: %{points}") % {points: bonuses.fetch([:row, category], 0)}, reserve]
      end
      rows << [_("Total: %{points}") % {points: match.total(player)}, *Array.new(columns, ""),
        "", _("Bonuses: %{points}") % {points: bonuses.values.sum}, ""]
      GameSurfaces::GridSpec.new(width: columns + 4, height: rows.size, header: score_sheet_title(state, player),
        cells: rows, row_origin: :top, hide_coordinates: true,
        row_actions: writable ? choices.map { |choice| GameSurfaces::Action.new(kind: 'dice', name: 'score', payload: {'category' => choice}) } : [],
        shortcuts: [announcement_shortcut(key: 'space', label: _("read the dice"), message: dice_text(state))])
    end

    def score_sheet_title(_state, player)
      _("Score sheet: %{player}") % {player: participant_name(player)}
    end

    def score_sheet_choices(state, player, view: :all)
      match = state[:match_model]
      columns = state[:options]["columns"]
      bonuses = match.bonuses(player)
      rows = match.sheet_view(player).filter_map do |category, entries|
        complete = entries.size >= columns
        next if (view == :unfilled && complete) || (view == :completed && !complete)

        cells = Array.new(columns) { |index| cell_label(entries[index]) }
        line = "#{category_label(category)}: #{cells.join(', ')}"
        line += "; " + (_("Reserve: %{count}") % {count: match.reserve(player, category)}) if category.is_a?(Integer)
        bonus = bonuses.fetch([:row, category], 0)
        line += "; " + (_("Bonus: %{points}") % {points: bonus}) if bonus.positive?
        line
      end
      if view == :all
        rows << (_("Bonuses: %{points}") % {points: bonuses.values.sum})
        rows << (_("Total: %{points}") % {points: match.total(player)})
      end
      rows.map { |line| ShortcutChoice.new(label: line, value: nil) }
    end

    def action_confirmation(selection, replay, actor)
      return unless selection['kind'] == 'dice' && selection['action'] == 'score' &&
        !replay.finished? && same_user?(actor, replay.current_player)

      match = replay.state[:match_model]
      category, cross = decode_choice(match, selection['category'])
      return unless cross && FiveDiceScoring::SCHOOL.include?(category) && match.rolls == 3 &&
        match.sheet_view(match.current_player).fetch(category).size < match.columns

      lines = [_("Record zero for %{category}?") % {category: category_label(category)}]
      points = match.bonuses(match.current_player).values.sum
      lines << (_("You will lose your bonuses (%{points} points).") % {points: points}) if points.positive?
      lines << _("You will not be able to earn any more bonuses in this game.") if match.school_zero_blocks_future_bonuses?(match.current_player)
      lines.join(' ')
    end

    def total_score(state, player)
      state[:match_model].total(player)
    end

    private

    def category_browser(state, player, other: false)
      label = other ? _("View another player's categories") : _("View unfilled categories")
      modifiers = other ? [:shift] : []
      title = score_sheet_title(state, player) if other
      completed = score_sheet_choices(state, player, view: :completed)
      completed << ShortcutChoice.new(label: _("No categories are complete yet.")) if completed.empty?
      alternate = browse_shortcut(key: 'f', modifiers: modifiers, label: label,
        prompt: [title, _("Completed categories")].compact.join('. '), choices: completed)
      unfilled = score_sheet_choices(state, player, view: :unfilled)
      unfilled << ShortcutChoice.new(label: _("The score sheet is full.")) if unfilled.empty?
      browse_shortcut(key: 'f', modifiers: modifiers, label: label,
        prompt: [title, _("Unfilled categories")].compact.join('. '), choices: unfilled, alternate_page: alternate)
    end

    def recorded_score_history(match, player, category, cross, event_id, before_bonuses)
      row = match.sheet_view(player).fetch(category)
      values = {player: participant_name(player), category: category_label(category), column: row.size}
      text = _("%{player} records %{points} in %{category}, column %{column}.") %
        values.merge(points: cross ? 0 : row.last)
      entries = [HistoryEntry.new(key: "score:#{event_id}", event_id: event_id, actor: player, kind: :score, text: text)]
      bonuses = match.bonuses(player)
      bonuses.each do |(kind, completed), points|
        next if before_bonuses.key?([kind, completed]) || points.zero?
        message = if kind == :row
          _("%{player} earns %{points} bonus points for completing %{category}.") % {
            player: participant_name(player), points: points, category: category_label(completed)}
        else
          _("%{player} earns %{points} bonus points for completing column %{column}.") % {
            player: participant_name(player), points: points, column: completed + 1}
        end
        entries << HistoryEntry.new(key: "bonus:#{event_id}:#{kind}", event_id: event_id, actor: player, kind: :bonus, text: message)
      end
      lost = before_bonuses.values.sum - bonuses.values.sum
      if lost.positive?
        entries << HistoryEntry.new(key: "bonus:#{event_id}:lost", event_id: event_id, actor: player, kind: :bonus,
          text: _("%{player} loses %{points} bonus points.") % {player: participant_name(player), points: lost})
      end
      entries
    end

    def category_value(match, category, dice, rolls, school: nil)
      result = match.preview(category, dice: dice, rolls: rolls)
      return unless result
      points, reserve_delta = result
      target = category.is_a?(Integer) ? category * 3 :
        {pair: 6, two_pairs: 12, triple: 9, four: 10, small_straight: 6,
         large_straight: 10, full_house: 10, poker: 12, chance: 23, even: 20, odd: 15}.fetch(category)
      school ||= school_strategy(match)
      points + school.value(category, reserve_delta, match.preview_bonus(category, points)) - target
    end

    def planning_key_for(match)
      entry = @planning_identity
      revision = match.planning_revision
      return entry[2] if entry && entry[0].equal?(match) && entry[1] == revision
      key = match.planning_key.freeze
      @planning_identity = [match, revision, key]
      key
    end

    def school_strategy(match, key = planning_key_for(match))
      entry = @school_plan
      return entry[1] if entry && entry[0] == key
      strategy = GeneralSchoolStrategy.new(match, match.current_player)
      @school_plan = [key, strategy]
      strategy
    end

    def cross_value(match, actor, category)
      category.is_a?(Integer) ? -100.0 - match.bonuses(actor).values.sum : -30.0
    end

    def bot_tail_position(state, _actor); state[:match_model]; end
    def bot_tail_slots(position, actor)
      position.sheet_view(actor).sum { |_,row|position.columns-row.size }
    end
    def bot_tail_identity(position, _actor); planning_key_for(position); end
    def bot_tail_choices(position, actor, dice, rolls)
      position.sheet_view(actor).flat_map do |category,row|
        next [] if row.size>=position.columns
        choices = []
        choices << category.to_s if position.forecast_record(actor,category,dice:dice,rolls:rolls)
        choices << "cross:#{category}" if rolls==3
        choices
      end
    end
    def bot_tail_record(position, actor, choice, dice, rolls)
      category,cross = decode_choice(position,choice)
      position.forecast_record(actor,category,dice:dice,rolls:rolls,cross:cross)
    end
    def bot_tail_total(position, actor); position.total(actor); end
    def bot_tail_eligible?(state, actor)
      model = state[:match_model]
      model.columns<3 || (state[:players]-[actor]).all? { |p|bot_tail_slots(model,p).zero? }
    end
    def bot_tail_target(state, actor)
      model = state[:match_model]
      rivals = state[:players]-[actor]
      return nil unless rivals.all? { |p|bot_tail_slots(model,p).zero? }
      rivals.map { |p|model.total(p) }.max
    end

    def decode_choice(match, value)
      raw = value.to_s
      [match.categories.find { |category| category.to_s == raw.delete_prefix("cross:") }, raw.start_with?("cross:")]
    end

    def category_label(category)
      return _("Even") if category == :even
      return _("Odd") if category == :odd
      return _("General (five of a kind)") if category == :poker
      key = category.is_a?(Integer) ? STANDARD_CATEGORIES.fetch(category - 1) : LABEL_KEYS.fetch(category, category.to_s)
      super(key)
    end

    def cell_label(value)
      return _("not filled") if value.nil?
      value == :cross ? "0" : value.to_s
    end
  end
end

require_relative 'generated/rulebooks/kosciane'
