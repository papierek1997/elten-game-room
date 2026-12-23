require_relative "ludo"

module GameRoomGames
  using GameRoomLocalization::Translations
  # Ludo with two bases per player on opposite sides of a doubled track. The
  # shared model derives the board from the base count; this class names the
  # bases, offers identical pawns once and keeps its own base-exit setting.
  class LudoTwoGates < Ludo
    include RecordedRules
    # Games recorded before this rule keep their impassable blockades.
    RECORDED_RULES = %w[six_passes_blockades].freeze
    GameRoomServerRandom.register('ludo_two_gates', ['roll'])

    def id
      "ludo_two_gates"
    end

    def name
      _("Ludo: two gates")
    end

    def short_description
      _("Ludo with eight pawns each: four start from each of your two gates on a doubled board and race to the home at the opposite gate.")
    end

    # A four-player game between bots can exceed the standard 4,096 records.
    def session_history_capacity(_options); 32_768; end

    # Tables and saves made with "any" keep their rule, but new settings offer
    # only the rolls of ordinary Ludo.
    def option_editor_definitions(selected = {})
      super.map do |definition|
        next definition unless definition.key == "base_exit"
        definition.dup.tap { |copy| copy.choices = definition.choices.reject { |choice| choice.value == "any" } }
      end
    end

    def table_preset_options(values)
      return values unless values["base_exit"] == "any"

      values.merge("base_exit" => "one_or_six")
    end

    def options_summary(options)
      normalize_options(options).except(*RECORDED_RULES) == default_options ? _("classic rules; eight pawns per player") : _("custom rules; eight pawns per player")
    end

    def options_from_json(value)
      parsed = value.to_s.empty? ? {} : JSON.parse(value.to_s)
      normalize_options(parsed.is_a?(Hash) ? parsed : {})
    rescue JSON::ParserError
      default_options
    end

    def custom_game_shortcuts(replay, viewer)
      playing = replay.players.any? { |player| same_user?(player, viewer) } && !eliminated_from_game?(replay, viewer)
      super + [announcement_shortcut(
        key: "g",
        label: playing ? _("read your gates") : _("read every player's gates"),
        message: gates_text(replay.state, playing ? [player_index(replay.players, viewer)] : replay.players.each_index)
      )]
    end

    private

    def bases_per_player; 2; end

    def group_identical_pawns?; true; end

    def passes_blockades?(options, roll)
      roll == 6 && options["six_passes_blockades"] == true
    end

    def base_exit_options
      [OptionDefinition.new(key: "base_exit", label: _("Rolls that let a pawn leave its base"), kind: :choice, default: "one_or_six", choices: [
        OptionChoice.new(value: "one_or_six", label: _("1 or 6")),
        OptionChoice.new(value: "six", label: _("only 6")),
        OptionChoice.new(value: "any", label: _("any roll"))
      ])]
    end

    def base_exit_roll?(options, roll)
      case options["base_exit"]
      when "any" then true
      when "six" then roll == 6
      else roll == 1 || roll == 6
      end
    end

    def gates_text(state, players)
      players.map do |player|
        gates = bases_per_player.times.map do |base|
          _("Base %{base}: enters at track %{entry}, finishes in home lane %{lane} before track %{turn}") % {
            base: gate_name(base),
            entry: entry_index(player, base) + 1,
            lane: gate_name(target_base(base)),
            turn: entry_index(player, target_base(base)) + 1
          }
        end
        _("%{player}: %{positions}.") % {player: display_player(state, state[:players][player]), positions: gates.join("; ")}
      end.join(" ")
    end

    def progress_label(player, pawn, progress)
      return _("base %{gate}") % {gate: gate_name(base_of(pawn))} if progress < 0
      return super unless progress.between?(LAP_LENGTH, FINISH_PROGRESS - 1)

      _("home lane %{gate}, square %{position} of %{total}") % {
        gate: gate_name(target_base(base_of(pawn))), position: progress - LAP_LENGTH + 1, total: HOME_LANE_LENGTH
      }
    end

    def base_status_labels(pawns)
      pawns.each_slice(PAWNS_PER_BASE).with_index.filter_map do |own, base|
        count = own.count(&:negative?)
        _("In base %{gate}: %{count}") % {gate: gate_name(base), count: count} if count > 0
      end
    end

    def displayed_move(player, data)
      _("%{player}, from %{from} to %{to}.") % {player: player,
        from: progress_label(data[:ludo_seat], data[:pawn], data[:from]),
        to: progress_label(data[:ludo_seat], data[:pawn], data[:to])}
    end

    def displayed_capture(player, opponent, data)
      _("%{player}: captured a pawn of %{opponent} on %{field}; back to base %{base}.") % {
        player: player, opponent: opponent, field: progress_label(data[:ludo_seat], data[:pawn], data[:to]),
        base: gate_name(data[:captured_base] - 1)}
    end

    def recorded_move(actor, _pawn, from, to)
      _("%{player} moved a pawn from %{from} to %{to}.") % {player: participant_name(actor), from: from, to: to}
    end

    def recorded_capture(actor, opponent, pawn)
      _("%{player} sent a pawn belonging to %{opponent} back to base %{base}.") % {
        player: participant_name(actor), opponent: participant_name(opponent), base: gate_name(base_of(pawn))
      }
    end

    # Bases and the home lanes in front of them are named by letters, so that
    # their names cannot be mistaken for track squares or pawn counts.
    def gate_name(base)
      base.zero? ? p_("Ludo base", "A") : p_("Ludo base", "B")
    end

    def recorded_pawn(pawn); {pawn: pawn}; end

    def recorded_capture_metadata(pawn, captured_pawn)
      super.merge(captured_base: base_of(captured_pawn) + 1)
    end
  end
end

require_relative 'generated/rulebooks/ludo_two_gates'
