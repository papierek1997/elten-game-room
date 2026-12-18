require_relative "ludo"

module GameRoomGames
  using GameRoomLocalization::Translations
  # Ludo with two bases per player on opposite sides of a doubled track. The
  # shared model derives the board from the base count; this class names the
  # bases, offers identical pawns once and keeps its own base-exit setting.
  class LudoTwoGates < Ludo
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

    def options_summary(options)
      normalize_options(options) == default_options ? _("classic rules; eight pawns per player") : _("custom rules; eight pawns per player")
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
            base: base + 1,
            entry: entry_index(player, base) + 1,
            lane: target_base(base) + 1,
            turn: entry_index(player, target_base(base)) + 1
          }
        end
        _("%{player}: %{positions}.") % {player: display_player(state, state[:players][player]), positions: gates.join("; ")}
      end.join(" ")
    end

    def progress_label(player, pawn, progress)
      return _("base %{gate}") % {gate: base_of(pawn) + 1} if progress < 0
      return super unless progress.between?(LAP_LENGTH, FINISH_PROGRESS - 1)

      _("home lane %{gate}, square %{position} of %{total}") % {
        gate: target_base(base_of(pawn)) + 1, position: progress - LAP_LENGTH + 1, total: HOME_LANE_LENGTH
      }
    end

    def base_status_labels(pawns)
      pawns.each_slice(PAWNS_PER_BASE).with_index(1).filter_map do |own, base|
        count = own.count(&:negative?)
        _("In base %{gate}: %{count}") % {gate: base, count: count} if count > 0
      end
    end

    # Pawns together in a base, on a square or at the finish form one entry.
    def pawn_browse_labels(state, rows)
      groups = rows.group_by { |player, pawn, progress| [player, progress_label(player, pawn, progress)] }
      groups.map do |(player, position), pawns|
        label = _("%{player}, %{position}") % {player: display_player(state, state[:players][player]), position: position}
        next label if pawns.one?

        label = n_("%{place}, %{count} pawn", "%{place}, %{count} pawns", pawns.length) % {place: label, count: pawns.length}
        blockade = state[:options]["blockades"] && on_track?(pawns.first.last)
        blockade ? _("%{place}, blockade") % {place: label} : label
      end
    end

    def displayed_move(player, data)
      _("%{player}, from %{from} to %{to}.") % {player: player,
        from: progress_label(data[:ludo_seat], data[:pawn], data[:from]),
        to: progress_label(data[:ludo_seat], data[:pawn], data[:to])}
    end

    def displayed_capture(player, opponent, data)
      _("%{player}: captured %{opponent} on %{field}; back to the base.") % {
        player: player, opponent: opponent, field: progress_label(data[:ludo_seat], data[:pawn], data[:to])}
    end

    def recorded_move(actor, _pawn, from, to)
      _("%{player} moved a pawn from %{from} to %{to}.") % {player: participant_name(actor), from: from, to: to}
    end

    def recorded_capture(actor, opponent, _pawn)
      _("%{player} sent a pawn belonging to %{opponent} back to the base.") % {
        player: participant_name(actor), opponent: participant_name(opponent)
      }
    end

    def recorded_pawn(pawn); {pawn: pawn}; end
  end
end

require_relative 'generated/rulebooks/ludo_two_gates'
