require_relative '../lib/board_preference_definition'
require_relative "../lib/game_bots"
require_relative "../lib/server_random"
require_relative "base"
require_relative "public_event_replay"
require_relative "../lib/game_history_view_cache"

require_relative "../lib/game_room_localization"

module GameRoomGames
  using GameRoomLocalization::Translations
  class Ludo < Base
    include PublicEventReplay
    def player_spatial_audio?; true; end
    GameRoomServerRandom.register('ludo', ['roll'])
    PAWNS_PER_BASE = 4
    SEATS = 4
    ENTRY_SPACING = 13
    # A pawn's own journey before its home lane, however long the track is.
    LAP_LENGTH = ENTRY_SPACING * SEATS
    FINISH_PROGRESS = 57
    HOME_LANE_LENGTH = FINISH_PROGRESS - LAP_LENGTH + 1
    # The furthest a turn of two sixes and one more roll can carry pawns.
    TURN_REACH = 18
    PAWN_MOVE_ACTION = "move_pawn"
    # Bot weights. A win outranks everything; letting a rival win next turn
    # has to outweigh bringing one more own pawn home (1,000 points).
    WINNING_SCORE = 1_000_000.0
    RIVAL_WIN_COST = 9_000.0
    SPOKEN_KINDS = %i[roll move capture pass turn_end].freeze

    def board_preference_definitions
      [GameRoomBoardPreference::Definition.new(key: 'player_labels', values: %w[names colours],
        command: 'toggle_player_labels', state_key: 'player_labels')]
    end

    def event_sound_cues(event:, before_replay:, after_replay:, history:, viewer:, random_variant:)
      action = event["action"].to_s
      if action == "roll"
        moved_automatically = history.any? { |entry| entry.kind == :move }
        return moved_automatically ? ["roll", "play2"] : "roll"
      end

      ["move", "move_pawn"].include?(action) ? "play2" : nil
    end

    def id
      "ludo"
    end

    def name
      _("Ludo")
    end

    def short_description
      _("Race your four pieces to the finish, sending your opponents' pieces back to base along the way.")
    end

    def minimum_players
      2
    end

    def maximum_players
      4
    end

    def supports_bots?
      true
    end

    def bot_strategy
      @bot_strategy ||= GameRoomBots::HeuristicStrategy.new
    end

    def option_definitions
      base_exit_options + [
        OptionDefinition.new(key: "extra_on_six", label: _("Roll again after a 6"), kind: :boolean, default: true),
        OptionDefinition.new(key: "exact_finish", label: _("An exact roll is required to reach the finish"), kind: :boolean, default: true),
        OptionDefinition.new(key: "three_sixes", label: _("Three consecutive sixes lose the turn"), kind: :boolean, default: true,
          visible_if: {"extra_on_six" => true}),
        OptionDefinition.new(key: "blockades", label: _("Two pawns of one player form a blockade"), kind: :boolean, default: true)
      ]
    end

    # Turning off exit on a six allows any roll. Tables and saves made that way
    # keep their rule, but new settings no longer offer it. An existing table
    # still shows the checkbox so its owner can restore the ordinary rule.
    def option_editor_definitions(selected = {})
      super.reject { |definition| definition.key == "enter_on_six" && selected["enter_on_six"] != false }
    end

    def table_preset_options(values)
      return values unless values["enter_on_six"] == false

      values.merge("enter_on_six" => true)
    end

    def options_summary(options)
      normalize_options(options) == default_options ? _("classic rules; four pawns per player") : _("custom rules; four pawns per player")
    end

    def options_from_json(value)
      parsed = value.to_s.empty? ? {} : JSON.parse(value.to_s)
      parsed = {} unless parsed.is_a?(Hash)
      normalize_options({"enter_on_one" => false}.merge(parsed))
    rescue JSON::ParserError
      normalize_options("enter_on_one" => false)
    end

    def rule_sections
      generated_rule_sections
    end

    def incremental_replay(replay, session, events, repository)
      return nil unless replay

      state = replay.state.merge(pawns: replay.state[:pawns].map(&:dup))
      accepted = replay.accepted_events.dup
      history = replay.history.dup
      reduce_public_events(state, events, repository, session, nil, history) { |row, _| accepted << row }
      public_replay_result(state, accepted, history)
    end

    def reduce_public_events(state, events, repository, session, _seen, history)
      events.each_with_index do |event, index|
        break if state[:winner] != nil
        if event["action"].to_s == "tournament_elimination"
          yield event, index if apply_tournament_elimination!(state, event, repository, history)
          next
        end
        actor = repository.actor_of(event, session)
        next if !same_user?(actor, state[:current_player])

        applied = case event["action"].to_s
        when "roll"
          apply_roll!(state, event, actor, repository, history)
        when PAWN_MOVE_ACTION
          apply_pawn_move!(state, event, actor, repository, history)
        when "move"
          apply_legacy_pawn_move!(state, event, actor, repository, history)
        else
          false
        end
        yield event, index if applied
      end
    end

    def public_replay_result(state, accepted, history)
      Replay.new(
        board: board_snapshot(state), players: state[:players], current_player: state[:current_player], winner: state[:winner],
        draw: false, accepted_events: accepted, history: history, state: state
      )
    end
    private :reduce_public_events, :public_replay_result

    def tournament_forfeit_continuation(replay, losing_unit:, options:)
      active = tournament_remaining_players(replay.state)
      return {'status'=>'unsupported'} if replay.finished? || !GameRoomParticipants.includes?(active, losing_unit)

      {'status'=>active.length > 2 ? 'continue' : 'cannot_continue'}
    end

    def legal_actions(replay, actor, context: nil)
      return [] if replay.finished? || !same_user?(replay.current_player, actor)
      return [{ "kind" => "dice", "action" => "roll" }] if replay.state[:phase] == :awaiting_roll

      player = player_index(replay.state[:players], actor)
      legal_pawn_indices(replay.state, player).map do |pawn|
        { "kind" => "pawn", "action" => "move", "pawn" => pawn.to_s }
      end
    end

    def surface_spec(replay, viewer)
      state = replay.state
      player = player_index(state[:players], viewer)
      own_turn = !replay.finished? && same_user?(state[:current_player], viewer)
      choosing = own_turn && state[:phase] == :moving
      items = if choosing
        move_choice_items(state, player)
      else
        main_status_items(replay, viewer)
      end
      activation_action = if own_turn && state[:phase] == :awaiting_roll
        GameSurfaces::Action.new(kind: "dice", name: "roll", source: "ludo_pawns")
      end
      GameSurfaces::PawnTrackSpec.new(
        id: "ludo_pawns",
        header: pawn_track_header(replay, viewer),
        items: items,
        empty_label: _("No pawns to display"),
        activation_action: activation_action,
        player_labels: board_presentation_preferences.to_h.fetch("player_labels", "names")
      )
    end

    def describe_event(event, repository, replay, _viewer)
      spoken_event_rows(event, repository, replay, &:text)
    end

    def history_presentation_depends_on_surface_state?; true; end

    def history_entries_for_display(replay, _viewer, surface_state: {})
      mode = surface_state.to_h.fetch("player_labels", board_presentation_preferences.to_h["player_labels"])
      @ludo_history_views ||= GameRoomHistoryViewCache.new(slots: 2)
      @ludo_history_views.project(replay.history, mode == "colours" ? 1 : 0) do |entry|
        data = entry.value
        next entry unless data.is_a?(Hash) && data.key?(:ludo_seat)
        copy = entry.dup
        copy.text = display_history_entry(entry, data, surface_state)
        copy
      end
    end

    def describe_event_for_display(event, repository, replay, _viewer, surface_state: {})
      spoken_event_rows(event, repository, replay) do |entry|
        data = entry.value
        data.is_a?(Hash) && data.key?(:ludo_seat) ? display_history_entry(entry, data, surface_state) : entry.text
      end
    end

    def turn_announcement(replay, viewer)
      return if replay == nil || replay.finished? || replay.current_player == nil
      return _("It is your turn.") if same_user?(replay.current_player, viewer)
      _("Turn: %{player}.") % {player: display_player(replay.state, replay.current_player)}
    end

    def turn_transition_history_entry(before_replay, after_replay, event_id:)
      entry = super
      entry.value = {ludo_seat: player_index(after_replay.players, entry.actor)}.freeze if entry
      entry
    end

    def result_text(replay)
      return super unless replay.winner
      _("%{player} won the game.") % {player: full_player(replay.state, replay.winner)}
    end

    def action_for(selection, replay, actor, context: nil)
      state = replay.state
      return [:finished, nil] if replay.finished?
      return [:not_your_turn, nil] if !same_user?(replay.current_player, actor)
      if ["dice", "command"].include?(selection["kind"].to_s) && selection["action"].to_s == "roll"
        return [:invalid, nil] if state[:phase] != :awaiting_roll || context == nil || context.random_source == nil

        if context.server_random
          return [:ok, ActionPlan.new(events: [GameRoomServerRandom.command(action: 'roll', count: 1, sides: 6)])]
        end
        value = context.random_source.roll(count: 1, sides: 6).values.first.to_i
        return [:ok, event_plan("roll", value.to_s)]
      end
      return [:invalid, nil] if state[:phase] != :moving
      return [:invalid, nil] if selection["kind"].to_s != "pawn" || selection["action"].to_s != "move"

      player = player_index(state[:players], actor)
      pawn_value = selection["pawn"].to_s
      return [:invalid_move, nil] if !/\A\d+\z/.match?(pawn_value)
      pawn = pawn_value.to_i
      return [:invalid_move, nil] if !legal_pawn_indices(state, player).include?(pawn)

      [:ok, event_plan(PAWN_MOVE_ACTION, pawn.to_s)]
    end

    def move_error(status)
      return _("This pawn cannot move after the current roll.") if status == :invalid_move

      super
    end

    def bot_action_score(replay, actor, action, context: nil)
      return 0.0 if action["action"].to_s == "roll"

      state = replay.state
      player = player_index(state[:players], actor)
      pawn = action["pawn"].to_i
      bot_pawn_score(state, player, pawn, extra_roll: true)
    end

    def bot_pawn_score(state, player, pawn, extra_roll: false)
      return -10_000.0 if !legal_pawn_indices(state, player).include?(pawn)

      before = state[:pawns][player][pawn]
      after = destination_progress(state, player, pawn)
      captures = capture_targets(state, player, pawn, after)
      moved = state.merge(pawns: state[:pawns].map(&:dup))
      moved[:pawns][player][pawn] = after
      captures.each { |other, index| moved[:pawns][other][index] = -1 }
      return WINNING_SCORE if moved[:pawns][player].all? { |progress| progress == FINISH_PROGRESS }

      score = after - before
      score += 1_000 if after == FINISH_PROGRESS
      score += 240 if before < 0
      score += captures.sum { |other, index| 180 + state[:pawns][other][index] * 6 }
      score += captures.map(&:first).uniq.sum { |other| finishing_pressure(state, other) - finishing_pressure(moved, other) }
      score += 80 if safe_progress?(player, pawn, after)
      score -= exposure_risk(moved, player, pawn, after) * (35 + after * 3)
      score += blockade_change(state, moved, player, pawn, before, after)
      rival_risk = rival_win_risk(moved, player) * RIVAL_WIN_COST
      return score - rival_risk unless extra_roll && state[:roll] == 6 && state[:options]["extra_on_six"]

      # Only the guaranteed next roll of the same player is considered.
      # Opponent turns are not skipped or replaced by imagined safe replies.
      # Every continuation carries the rivals' winning chance it leaves behind.
      score + (1..6).sum do |roll|
        next -rival_risk if roll == 6 && state[:options]["three_sixes"] && state[:consecutive_sixes].to_i >= 2
        following = moved.merge(roll: roll)
        legal_pawn_indices(following, player).map { |index| bot_pawn_score(following, player, index) }.max || -rival_risk
      end / 6.0
    end
    private :bot_pawn_score

    def bot_position_value(replay, actor)
      return bot_reward(replay, actor) * 1_000_000.0 if replay.finished?
      player = player_index(replay.players, actor)
      own = replay.state[:pawns][player].sum { |progress| progress < 0 ? -8 : progress }
      others = replay.state[:pawns].each_with_index.reject { |_pawns, index| index == player }
        .sum { |pawns, _index| pawns.sum { |progress| progress < 0 ? -8 : progress } }
      own * 5.0 - others * 2.0
    end

    def bot_search_key(replay, actor)
      state = replay.state
      seats = state[:pawns].map { |own| own.join(',') }.join('/')
      "#{player_index(replay.players, actor)}:#{player_index(replay.players, replay.current_player)}:#{state[:phase]}:#{state[:roll]}:#{state[:consecutive_sixes]}:#{seats}:#{canonical_json(state[:options])}"
    end

    def custom_game_shortcuts(replay, viewer)
      player = player_index(replay.state[:players], viewer)
      player = nil if eliminated_from_game?(replay, viewer)
      ordered = replay.state[:players].rotate(player || 0)
      shortcuts = ordered.each_with_index.map do |owner, index|
        announcement_shortcut(key: (index + 1).to_s,
          label: _("read positions: %{player}") % { player: display_player(replay.state, owner) },
          message: _("%{player}: %{positions}.") % {
            player: display_player(replay.state, owner),
            positions: pawn_status_labels(replay.state, player_index(replay.state[:players], owner)).join("; ")
          })
      end
      shortcuts + [
        announcement_shortcut(key: "c", label: _("read players' colours"),
          message: replay.players.each_with_index.map { |name, index| "#{participant_name(name)}, #{player_colour(index)}" }.join("; ")),
        surface_shortcut(key: "c", modifiers: [:control], label: _("switch between player names and colours"),
          command: "toggle_player_labels", payload: {"names" => _("Player names."), "colours" => _("Player colours.")}),
        *own_pawn_shortcuts(replay.state, viewer, player),
        GameShortcut.new(
          key: "p",
          modifiers: [:shift],
          label: player ? _("read the opponents' pawn positions") : _("read all players' pawn positions"),
          kind: :announcement,
          message: opponents_pawn_positions_text(replay.state, viewer)
        ),
        browse_shortcut(
          key: "v",
          modifiers: [:shift],
          label: _("browse all pawns"),
          prompt: _("All pawns"),
          choices: all_pawn_browse_choices(replay.state)
        )
      ]
    end

    def shortcut_features; super + [:last_roll]; end
    def shortcut_feature_data(feature, replay, viewer)
      if feature == :turn && replay.finished? && replay.winner
        return {message: _("%{player} wins the game.") % {player: full_player(replay.state, replay.winner)}}
      end
      if feature == :turn && !replay.finished?
        return {message: _("Turn: %{player}.") % {player: display_player(replay.state, replay.current_player)}}
      end
      if feature == :material
        return {label: _("read how many pawns each player has at the finish"), message: replay.players.each_with_index.map { |name, index|
          if eliminated_seat?(replay.state, index)
            next _("%{player}: %{positions}") % {player: full_player(replay.state, name), positions: _("out of the game")}
          end
          _("%{player}: %{count} at the finish") % {player: full_player(replay.state, name), count: replay.state[:pawns][index].count(FINISH_PROGRESS)}
        }.join("; ")}
      end
      return super unless feature == :last_roll
      roll = replay.state[:last_roll]
      { message: roll == nil ? _("The dice have not been rolled.") : _("%{player}, %{dice}.") % {
        player: display_player(replay.state, replay.state[:last_roll_player]), dice: roll } }
    end

    private

    # The whole board follows from the number of bases: every base adds four
    # pawns and one lap, and a pawn finishes beside its owner's next base.
    def bases_per_player; 1; end

    def pawns_per_player; bases_per_player * PAWNS_PER_BASE; end

    def outer_length; bases_per_player * LAP_LENGTH; end

    def base_of(pawn); pawn / PAWNS_PER_BASE; end

    def target_base(base); (base + 1) % bases_per_player; end

    def entry_index(player, base)
      player * ENTRY_SPACING + base * LAP_LENGTH
    end

    def global_track_index(player, pawn, progress)
      (entry_index(player, base_of(pawn)) + progress) % outer_length
    end

    def on_track?(progress); progress.between?(0, LAP_LENGTH - 1); end

    def safe_track_index?(index); (index % ENTRY_SPACING).zero?; end

    def base_exit_options
      [
        OptionDefinition.new(key: "enter_on_six", label: _("A 6 allows leaving the base"), kind: :boolean, default: true),
        OptionDefinition.new(key: "enter_on_one", label: _("A 1 allows leaving the base"), kind: :boolean, default: true,
          visible_if: {"enter_on_six" => true})
      ]
    end

    def base_exit_roll?(options, roll)
      !options["enter_on_six"] || roll == 6 || (roll == 1 && options["enter_on_one"])
    end

    # Recorded classic games list every pawn separately. Offering a group once
    # can turn a choice into an automatic move, so it would change their replay.
    def group_identical_pawns?; false; end

    # Spectators and eliminated players have no pawns of their own to read.
    def own_pawn_shortcuts(state, viewer, player)
      return [] if player == nil

      [
        announcement_shortcut(
          key: "p",
          label: _("read your pawn positions"),
          message: pawn_positions_text(state, viewer)
        ),
        browse_shortcut(
          key: "v",
          label: _("browse your pawns"),
          prompt: _("Your pawns"),
          choices: own_pawn_browse_choices(state, viewer)
        )
      ]
    end

    def eliminated_seat?(state, player)
      state.fetch(:tournament_eliminations, []).flatten.include?(state[:players][player])
    end

    # Elimination keeps the seat, colour and history; only its pawns leave.
    def apply_tournament_elimination!(state, event, repository, history)
      departed = tournament_elimination_players(event, players: state[:players])
      active = tournament_remaining_players(state)
      return false unless departed && (departed - active).empty? && (active - departed).length >= 2

      state[:tournament_eliminations] = state.fetch(:tournament_eliminations, []) + [departed]
      event_id = repository.event_id(event)
      departed.each do |name|
        seat = player_index(state[:players], name)
        state[:pawns][seat] = []
        history << HistoryEntry.new(
          key: "departure:#{event_id}:#{seat}", event_id: event_id, actor: name, kind: :departure,
          text: _("%{player} left this game.") % {player: participant_name(name)}, value: {ludo_seat: seat}.freeze
        )
      end
      advance_turn!(state, state[:current_player]) if departed.include?(state[:current_player])
      true
    end

    def player_colour(index)
      # Explicit calls keep these translated in source extraction, too.
      [_("red"), _("blue"), _("yellow"), _("green")][index]
    end

    def display_player(state, name)
      index = player_index(state[:players], name)
      mode = board_presentation_preferences.to_h.fetch('player_labels', 'names')
      mode == 'colours' && index != nil ? player_colour(index) : participant_name(name)
    end

    def full_player(state, name)
      index = player_index(state[:players], name)
      historical_player(name, index)
    end

    def historical_player(name, index, presentation = {})
      mode = presentation.to_h.fetch("player_labels", board_presentation_preferences.to_h["player_labels"])
      mode == "colours" && index != nil ? player_colour(index) : participant_name(name)
    end

    def starting_history(players)
      entry = super
      entry.value = {ludo_seat: nil, players: players.dup.freeze}.freeze
      entry
    end

    def spoken_event_rows(event, repository, replay)
      event_id = repository.event_id(event).to_i
      GameRoomSnapshot.history_for_event(replay.history, event_id).filter_map do |entry|
        yield entry if SPOKEN_KINDS.include?(entry.kind)
      end
    end

    def display_history_entry(entry, data, presentation)
      player = historical_player(entry.actor, data[:ludo_seat], presentation)
      case entry.kind
      when :start
        _("Game started: %{players}.") % {players: data[:players].each_with_index.map { |name, i| historical_player(name, i, presentation) }.join(", ")}
      when :roll
        _("%{player} rolled %{value}.") % {player: player, value: data[:roll]}
      when :turn_end
        _("%{player}: three consecutive sixes; end of turn.") % {player: player}
      when :pass
        _("%{player}: no legal move.") % {player: player}
      when :move
        text = displayed_move(player, data)
        data[:passed_blockade] ? with_passed_blockade(text) : text
      when :capture
        text = displayed_capture(player, historical_player(data[:opponent], data[:opponent_seat], presentation), data)
        data[:count] > 1 ? _("%{text} Capture %{index} of %{count}.") % {text: text, index: data[:index], count: data[:count]} : text
      when :departure
        _("%{player} left this game.") % {player: player}
      when :turn
        _("Turn: %{player}.") % {player: player}
      when :result
        _("%{player} won the game.") % {player: player}
      else
        entry.text
      end
    end

    def displayed_move(player, data)
      _("%{player}, %{from} %{to}.") % {player: player,
        from: progress_from(data[:ludo_seat], data[:from]), to: progress_to(data[:ludo_seat], data[:to])}
    end

    def displayed_capture(player, opponent, data)
      _("%{player}: captured %{opponent}, %{from}; back to the base.") % {
        player: player, opponent: opponent, from: progress_from(data[:ludo_seat], data[:to])}
    end

    def progress_from(player, progress)
      return _("from the base") if progress < 0
      return _("from the finish") if progress == FINISH_PROGRESS
      return _("from home lane %{position}") % {position: progress - LAP_LENGTH + 1} if progress >= LAP_LENGTH
      _("from track %{position}") % {position: global_track_index(player, 0, progress) + 1}
    end

    def progress_to(player, progress)
      return _("to the base") if progress < 0
      return _("to the finish") if progress == FINISH_PROGRESS
      return _("to home lane %{position}") % {position: progress - LAP_LENGTH + 1} if progress >= LAP_LENGTH
      _("to track %{position}") % {position: global_track_index(player, 0, progress) + 1}
    end

    def main_status_items(replay, viewer)
      label = if replay.finished?
        result_text(replay) || _("The game is finished.")
      elsif same_user?(replay.state[:current_player], viewer) && replay.state[:phase] == :awaiting_roll
        _("Roll the die")
      else
        _("Waiting for a move: %{player}") % { player: display_player(replay.state, replay.state[:current_player]) }
      end
      [GameSurfaces::PawnTrackItem.new(id: "status", label: label)]
    end

    def pawn_track_header(replay, viewer)
      state = replay.state
      if !replay.finished? && same_user?(state[:current_player], viewer) && state[:phase] == :moving
        _("You rolled %{value}. Choose a pawn to move") % { value: state[:roll] }
      else
        name
      end
    end

    def move_choice_items(state, player)
      legal_pawn_indices(state, player).map do |pawn|
        GameSurfaces::PawnTrackItem.new(
          id: "move:#{pawn}",
          label: move_choice_label(state, player, pawn),
          action: GameSurfaces::Action.new(
            kind: "pawn", name: "move", payload: { "pawn" => pawn.to_s }, source: "ludo_pawns"
          )
        )
      end
    end

    def move_choice_label(state, player, pawn)
      before = state[:pawns][player][pawn]
      after = destination_progress(state, player, pawn)
      label = _("%{player}, %{from}; will move to %{to}") % {
        player: display_player(state, state[:players][player]),
        from: progress_label(player, pawn, before),
        to: progress_label(player, pawn, after)
      }
      label = with_capture_owners(state, label, capture_targets(state, player, pawn, after))
      label = _("%{move}; safe field") % { move: label } if on_track?(after) && safe_progress?(player, pawn, after)
      if state[:options]["blockades"]
        if passed_blockade?(state, player, pawn, before, after)
          label = _("%{move}; passes a blockade") % {move: label}
        end
        if on_track?(before) && pawns_on_square(state, player, global_track_index(player, pawn, before)).length == 2
          label = _("%{move}; breaks a blockade") % {move: label}
        end
        if on_track?(after) && pawns_on_square(state, player, global_track_index(player, pawn, after)).length == 1
          label = _("%{move}; forms a blockade") % {move: label}
        end
      end
      label
    end

    # Name whose pawns a move would send back, in seating order. Several
    # owners can only be hit together where blockades are switched off.
    def with_capture_owners(state, label, captures)
      return label if captures.empty?

      owners = captures.map(&:first).tally.sort.map { |other, count| [display_player(state, state[:players][other]), count] }
      if captures.one?
        return _("%{move}; captures a pawn of %{player}") % {move: label, player: owners.first.first}
      end

      pawns = owners.map do |owner, count|
        n_("%{count} pawn of %{player}", "%{count} pawns of %{player}", count) % {count: count, player: owner}
      end
      _("%{move}; captures %{pawns}") % {move: label, pawns: pawns.join(", ")}
    end

    def pawn_status_labels(state, player)
      return [_("out of the game")] if eliminated_seat?(state, player)

      pawns = state[:pawns][player]
      labels = base_status_labels(pawns)
      rows = pawns.each_with_index.filter_map do |progress, pawn|
        [player, pawn, progress] unless progress < 0 || progress == FINISH_PROGRESS
      end
      labels.concat(pawn_browse_labels(state, rows, include_player: false))
      finished = pawns.count { |progress| progress == FINISH_PROGRESS }
      if finished > 0
        labels << _("At the finish: %{count} of %{total} pawns") % { count: finished, total: pawns_per_player }
      end
      labels
    end

    def base_status_labels(pawns)
      count = pawns.count(&:negative?)
      count > 0 ? [_("In base: %{count}") % { count: count }] : []
    end

    def own_pawn_browse_choices(state, viewer)
      player = player_index(state[:players], viewer)
      rows = state[:pawns][player].each_with_index.map { |progress, pawn| [player, pawn, progress] }
      shortcut_choices(pawn_browse_labels(state, rows))
    end

    def all_pawn_browse_choices(state)
      rows = state[:players].each_index.flat_map do |player|
        state[:pawns][player].each_with_index.map do |progress, pawn|
          [player, pawn, progress]
        end
      end
      # Shared field numbers expose neighbours across owners. Private home
      # lanes, bases and finished pawns follow the common track, without loss.
      rows.sort_by! do |player, pawn, progress|
        if on_track?(progress)
          [0, global_track_index(player, pawn, progress), player, pawn]
        else
          zone = progress < 0 ? 2 : progress == FINISH_PROGRESS ? 3 : 1
          [zone, player, progress, pawn]
        end
      end
      shortcut_choices(pawn_browse_labels(state, rows))
    end

    # Group read-only positions in both variants. Legal move identity and
    # automatic movement are deliberately independent of these descriptions.
    def pawn_browse_labels(state, rows, include_player: true)
      groups = rows.group_by { |player, pawn, progress| [player, progress_label(player, pawn, progress)] }
      groups.map do |(player, position), pawns|
        label = include_player ? _("%{player}, %{position}") % {
          player: display_player(state, state[:players][player]), position: position} : position
        next label if pawns.one?
        # On the track a group matters as a blockade, not as a number of pawns.
        if state[:options]["blockades"] && on_track?(pawns.first.last)
          next _("%{place}, blockade") % {place: label}
        end

        n_("%{place}, %{count} pawn", "%{place}, %{count} pawns", pawns.length) % {place: label, count: pawns.length}
      end
    end

    def shortcut_choices(labels)
      labels.each_with_index.map do |label, index|
        ShortcutChoice.new(value: index, label: label)
      end
    end

    def pawn_positions_text(state, viewer)
      player = player_index(state[:players], viewer)
      _("%{player}: %{positions}.") % { player: display_player(state, viewer), positions: pawn_status_labels(state, player).join("; ") }
    end

    def opponents_pawn_positions_text(state, viewer)
      viewer_index = player_index(state[:players], viewer)
      viewer_index = nil if viewer_index && eliminated_seat?(state, viewer_index)
      positions = state[:players].each_index.filter_map do |player|
        next if player == viewer_index

        _("%{player}: %{positions}") % {
          player: display_player(state, state[:players][player]),
          positions: pawn_status_labels(state, player).join("; ")
        }
      end
      positions.join("; ")
    end

    def initial_state(players, options)
      {
        players: players, options: options, current_player: players[0], phase: :awaiting_roll, roll: nil, last_roll: nil,
        consecutive_sixes: 0, pawns: Array.new(players.length) { Array.new(pawns_per_player, -1) }, winner: nil
      }
    end

    def apply_roll!(state, event, actor, repository, history)
      return false if state[:phase] != :awaiting_roll
      return false unless GameRoomServerRandom.valid_dice_event?(event, count: 1, sides: 6)
      value = event["value"].to_i
      return false if !value.between?(1, 6)

      state[:roll] = value
      state[:last_roll] = value
      state[:last_roll_player] = actor
      state[:consecutive_sixes] = value == 6 ? state[:consecutive_sixes] + 1 : 0
      event_id = repository.event_id(event)
      player = player_index(state[:players], actor)
      history << HistoryEntry.new(
        key: "roll:#{event_id}", text: _("%{player} rolled %{value}.") % { player: participant_name(actor), value: value },
        event_id: event_id, actor: actor, kind: :roll, value: {ludo_seat: player, roll: value}.freeze
      )
      if state[:options]["three_sixes"] && state[:consecutive_sixes] >= 3
        history << HistoryEntry.new(
          key: "three_sixes:#{event_id}", text: _("Three consecutive sixes; %{player}'s turn ends.") % { player: participant_name(actor) },
          event_id: event_id, actor: actor, kind: :turn_end, value: {ludo_seat: player}.freeze
        )
        advance_turn!(state, actor)
        return true
      end

      choices = legal_pawn_indices(state, player)
      if choices.empty?
        history << HistoryEntry.new(
          key: "no_move:#{event_id}", text: _("%{player} has no legal pawn move.") % { player: participant_name(actor) },
          event_id: event_id, actor: actor, kind: :pass, value: {ludo_seat: player}.freeze
        )
        if value == 6 && state[:options]["extra_on_six"]
          state[:phase] = :awaiting_roll
          state[:roll] = nil
        else
          advance_turn!(state, actor)
        end
      elsif choices.length == 1
        state[:phase] = :moving
        apply_pawn_move_index!(state, actor, player, choices.first, event_id, history)
      else
        state[:phase] = :moving
      end
      true
    end

    def apply_pawn_move!(state, event, actor, repository, history, value: event["value"])
      return false if state[:phase] != :moving
      player = player_index(state[:players], actor)
      pawn = Integer(value.to_s, 10)
      return false if !legal_pawn_indices(state, player).include?(pawn)

      apply_pawn_move_index!(state, actor, player, pawn, repository.event_id(event), history)
      true
    rescue ArgumentError
      false
    end

    def apply_legacy_pawn_move!(state, event, actor, repository, history)
      pawn_field = event["value"].to_s.split(";").find { |field| field.start_with?("pawn=") }
      return false if pawn_field == nil

      apply_pawn_move!(state, event, actor, repository, history, value: pawn_field.split("=", 2)[1])
    end

    def apply_pawn_move_index!(state, actor, player, pawn, event_id, history)
      previous = state[:pawns][player][pawn]
      destination = destination_progress(state, player, pawn)
      captured = capture_targets(state, player, pawn, destination)
      move = {ludo_seat: player, from: previous, to: destination, **recorded_pawn(pawn)}
      move[:passed_blockade] = true if passed_blockade?(state, player, pawn, previous, destination)
      state[:pawns][player][pawn] = destination
      captured.each { |other, index| state[:pawns][other][index] = -1 }
      text = recorded_move(actor, pawn, progress_label(player, pawn, previous), progress_label(player, pawn, destination))
      text = with_passed_blockade(text) if move[:passed_blockade]
      history << HistoryEntry.new(
        key: "move:#{event_id}", text: text, event_id: event_id, actor: actor,
        kind: :move, field: progress_label(player, pawn, destination),
        value: move.freeze
      )
      captured.each_with_index do |(other, captured_pawn), index|
        history << HistoryEntry.new(
          key: "capture:#{event_id}:#{other}:#{captured_pawn}",
          text: recorded_capture(actor, state[:players][other], captured_pawn),
          event_id: event_id, actor: actor, kind: :capture,
          value: {ludo_seat: player, opponent: state[:players][other], opponent_seat: other,
            to: destination, index: index + 1, count: captured.length, **recorded_capture_metadata(pawn, captured_pawn)}.freeze
        )
      end
      if state[:pawns][player].all? { |progress| progress == FINISH_PROGRESS }
        state[:winner] = actor
        state[:current_player] = nil
        state[:phase] = :finished
        result = result_history(event_id: event_id, winner: actor)
        result.value = {ludo_seat: player}.freeze
        history << result
      elsif state[:roll] == 6 && state[:options]["extra_on_six"]
        state[:phase] = :awaiting_roll
        state[:roll] = nil
      else
        advance_turn!(state, actor)
      end
    end

    def with_passed_blockade(text)
      _("%{text} Passed a blockade.") % {text: text}
    end

    def recorded_move(actor, pawn, from, to)
      _("%{player} moved pawn %{pawn} from %{from} to %{to}.") % {
        player: participant_name(actor), pawn: pawn + 1, from: from, to: to
      }
    end

    def recorded_capture(actor, opponent, pawn)
      _("%{player} sent pawn %{pawn} belonging to %{opponent} back to the base.") % {
        player: participant_name(actor), pawn: pawn + 1, opponent: participant_name(opponent)
      }
    end

    # Extra move metadata needed to describe a pawn's position later.
    def recorded_pawn(_pawn); {}; end

    def recorded_capture_metadata(pawn, _captured_pawn); recorded_pawn(pawn); end

    def legal_pawn_indices(state, player)
      return [] if player == nil || state[:roll] == nil
      roll = state[:roll].to_i
      offered = {}
      state[:pawns][player].each_index.filter_map do |pawn|
        current = state[:pawns][player][pawn]
        next if current == FINISH_PROGRESS
        next if group_identical_pawns? && offered[[base_of(pawn), current]]

        destination = if current < 0
          next unless base_exit_roll?(state[:options], roll)
          0
        else
          current + roll
        end
        if destination > FINISH_PROGRESS
          next if state[:options]["exact_finish"]
          destination = FINISH_PROGRESS
        end
        next if blocked_path?(state, player, pawn, current, destination)

        offered[[base_of(pawn), current]] = true
        pawn
      end
    end

    def destination_progress(state, player, pawn)
      current = state[:pawns][player][pawn]
      current < 0 ? 0 : [current + state[:roll].to_i, FINISH_PROGRESS].min
    end

    def blocked_path?(state, player, pawn, current, destination, roll: state[:roll], blockades: nil)
      return false if !state[:options]["blockades"] || current < 0
      first = passes_blockades?(state[:options], roll) ? destination : current + 1
      (first..destination).any? { |progress| opposing_blockade?(state, player, pawn, progress, blockades) }
    end

    def opposing_blockade?(state, player, pawn, progress, blockades = nil)
      return false unless on_track?(progress)
      global = global_track_index(player, pawn, progress)
      return blockades[global].any? { |other| other != player } if blockades

      state[:pawns].each_index.any? { |other| other != player && pawns_on_square(state, other, global).length >= 2 }
    end

    def passed_blockade?(state, player, pawn, before, after)
      return false if !state[:options]["blockades"] || before < 0
      return false unless passes_blockades?(state[:options], state[:roll])

      ((before + 1)...after).any? { |progress| opposing_blockade?(state, player, pawn, progress) }
    end

    # Crossing never allows a move to end on a blockade. Leaving the base
    # for the pawn's own safe entry square is a separate rule.
    def passes_blockades?(_options, _roll); false; end

    def pawns_on_square(state, player, global)
      state[:pawns][player].each_with_index.filter_map do |progress, pawn|
        pawn if on_track?(progress) && global_track_index(player, pawn, progress) == global
      end
    end

    def capture_targets(state, player, pawn, progress)
      return [] unless on_track?(progress)
      global = global_track_index(player, pawn, progress)
      return [] if safe_track_index?(global)
      state[:pawns].each_index.flat_map do |other|
        other == player ? [] : pawns_on_square(state, other, global).map { |index| [other, index] }
      end
    end

    def exposure_risk(state, player, pawn, progress)
      return 0 if !on_track?(progress) || safe_progress?(player, pawn, progress)
      opponent_threats(state, player)[global_track_index(player, pawn, progress)]
    end

    # For every shared square, the number of die values with which each opponent
    # could land there, added up. The look-ahead after a six asks about several
    # hundred positions, so blockades are found once per position.
    def opponent_threats(state, player)
      key = "#{player}|#{state[:pawns].map { |own| own.join(',') }.join('/')}|#{state[:options].to_a.flatten.join(',')}"
      @ludo_threats ||= {}
      return @ludo_threats[key] if @ludo_threats.key?(key)

      @ludo_threats.clear if @ludo_threats.length >= 1024
      blockades = blockade_owners(state)
      threats = Hash.new(0)
      state[:pawns].each_index do |other|
        next if other == player
        (1..6).each do |roll|
          landing_squares(state, other, roll, blockades).each { |global| threats[global] += 1 }
        end
      end
      @ludo_threats[key] = threats
    end

    def blockade_owners(state)
      owners = Hash.new { |_hash, _global| [].freeze }
      return owners unless state[:options]["blockades"]

      state[:pawns].each_with_index do |own, player|
        squares = own.each_with_index.filter_map do |progress, pawn|
          global_track_index(player, pawn, progress) if on_track?(progress)
        end
        squares.tally.each { |global, count| owners[global] += [player] if count >= 2 }
      end
      owners
    end

    def landing_squares(state, player, roll, blockades)
      state[:pawns][player].each_with_index.filter_map do |current, pawn|
        next if current == FINISH_PROGRESS
        next if current < 0 && !base_exit_roll?(state[:options], roll)

        destination = current < 0 ? 0 : current + roll
        next unless on_track?(destination)
        next if blocked_path?(state, player, pawn, current, destination, roll: roll, blockades: blockades)
        global_track_index(player, pawn, destination)
      end.uniq
    end

    def safe_progress?(player, pawn, progress)
      progress >= LAP_LENGTH || safe_track_index?(global_track_index(player, pawn, progress))
    end

    # A blockade is worth the rivals it holds up within one roll behind it.
    # Splitting one also leaves the remaining pawn open to capture.
    def blockade_change(state, moved, player, pawn, before, after)
      return 0 unless state[:options]["blockades"]

      change = 0
      if on_track?(after)
        global = global_track_index(player, pawn, after)
        change += blockade_value(moved, player, global) if pawns_on_square(moved, player, global).length == 2
      end
      if on_track?(before)
        global = global_track_index(player, pawn, before)
        left = pawns_on_square(moved, player, global)
        if left.length == 1
          progress = moved[:pawns][player][left.first]
          change -= blockade_value(state, player, global)
          change -= exposure_risk(moved, player, left.first, progress) * (35 + progress * 3)
        end
      end
      change
    end

    def blockade_value(state, player, global)
      held = state[:pawns].each_with_index.sum do |own, other|
        next 0 if other == player
        own.each_with_index.count do |progress, pawn|
          next false unless on_track?(progress)
          distance = (global - global_track_index(other, pawn, progress)) % outer_length
          distance.between?(1, 6) && progress + distance < LAP_LENGTH
        end
      end
      20 + held * 25
    end

    def remaining_distance(state, player)
      state[:pawns][player].sum { |progress| FINISH_PROGRESS - [progress, -1].max }
    end

    # How close a rival is to winning, counted over a last lap. Sending back
    # the pawn that wins the game is worth more than any other capture.
    def finishing_pressure(state, player)
      [1.0 - remaining_distance(state, player) / (FINISH_PROGRESS + 1.0), 0.0].max * 1_500
    end

    # The chance that some rival wins before this player's next turn.
    def rival_win_risk(state, player)
      safe = 1.0
      state[:players].each_index do |other|
        next if other == player || state[:pawns][other].empty? || remaining_distance(state, other) > TURN_REACH
        safe *= 1.0 - turn_win_chance(state, other, 1)
      end
      1.0 - safe
    end

    def turn_win_chance(state, player, throw)
      return 0.0 if remaining_distance(state, player) > 6 * (4 - throw)

      (1..6).sum do |roll|
        next 0.0 if roll == 6 && throw == 3 && state[:options]["three_sixes"]
        rolled = state.merge(roll: roll)
        again = roll == 6 && throw < 3 && state[:options]["extra_on_six"]
        chances = legal_pawn_indices(rolled, player).map do |pawn|
          own = state[:pawns][player].dup
          own[pawn] = destination_progress(rolled, player, pawn)
          next 1.0 if own.all? { |progress| progress == FINISH_PROGRESS }
          next 0.0 unless again
          pawns = state[:pawns].dup
          pawns[player] = own
          turn_win_chance(state.merge(pawns: pawns), player, throw + 1)
        end
        chances.max || (again ? turn_win_chance(state, player, throw + 1) : 0.0)
      end / 6.0
    end

    def advance_turn!(state, actor)
      index = player_index(state[:players], actor)
      state[:current_player] = (state[:players].rotate(index + 1) & tournament_remaining_players(state)).first
      state[:phase] = :awaiting_roll
      state[:roll] = nil
      state[:consecutive_sixes] = 0
    end

    def board_snapshot(state)
      state[:pawns].map(&:dup)
    end

    def progress_label(player, pawn, progress)
      return _("base") if progress < 0
      return _("finish") if progress == FINISH_PROGRESS
      if progress >= LAP_LENGTH
        return _("home lane %{position} of %{total}") % {
          position: progress - LAP_LENGTH + 1,
          total: HOME_LANE_LENGTH
        }
      end

      _("track %{position}") % { position: global_track_index(player, pawn, progress) + 1 }
    end
  end
end

require_relative 'generated/rulebooks/ludo'
