require_relative "base"
require_relative "backgammon_support/backgammon_rules"
require_relative "backgammon_support/backgammon_bot"
require_relative "../lib/server_random"
require_relative "../lib/game_bots"
require_relative "../lib/game_replay_cache"
require_relative "../lib/game_history_view_cache"

module GameRoomGames
  using GameRoomLocalization::Translations
  class Backgammon < Base
    include PublicHistoryAnnouncements
    GameRoomServerRandom.register("backgammon", %w[opening roll])

    def event_sound_cues(event:, before_replay:, after_replay:, history:, viewer:, random_variant:)
      return 'roll' if %w[opening roll].include?(event['action'])
      return {'double' => 'poker_raise', 'take' => 'poker_call', 'drop' => 'poker_fold'}[event['action']] if %w[double take drop].include?(event['action'])
      return unless event["action"] == "move"

      'play2' if history.any? { |entry| entry.kind == :move }
    end

    def id; "backgammon"; end
    def name; _("Backgammon"); end
    def round_ended?(history:, **context)
      history.any? { |entry| entry.key.to_s.start_with?('game:') } || super(history: history, **context)
    end
    def score_target(replay); replay.state[:target]; end

    def round_timing_event_ids(replay, repository:)
      ids = replay.history.filter_map { |entry| entry.event_id if entry.key.to_s.start_with?('game:') }
      replay.finished? ? [ids[-2], ids[-1]] : [ids[-1], nil]
    end
    def short_description; _("Move your checkers home and bear them all off before your opponent."); end
    def notification_option_keys(options)
      ['variant', *(options['score_limit'].to_i.positive? ? ['score_limit'] : []), *(options['doubling_cube'] ? ['doubling_cube'] : [])]
    end
    def notification_variant(options)
      [notification_choice(options, 'variant'), notification_points(options, 'score_limit'),
        (options['doubling_cube'] == true ? _("Doubling cube") : nil)].compact.join(', ')
    end
    def supports_bots?; true; end
    def session_history_capacity(options)
      # A LongGammon win alone needs at least 60 checker moves. In longer
      # matches preserve room for rolls, both players and repeated games.
      settings = normalize_options(options)
      threshold = settings["variant"] == "long" ? 6 : 15
      32_768 if settings["score_limit"].to_i > threshold
    end
    def player_spatial_audio?; true; end
    def bot_strategy; @bot_strategy ||= GameRoomBots::HeuristicStrategy.new; end
    def tournament_capabilities(options: {}); super.merge(player_counts: [].freeze).freeze; end

    def rule_sections; generated_rule_sections; end

    def option_definitions
      [OptionDefinition.new(key: "variant", label: _("Variant"), kind: :choice, default: "classic", choices: [
        OptionChoice.new(value: "classic", label: p_("Backgammon variant", "Classic")),
        OptionChoice.new(value: "nack", label: _("Nackgammon")),
        OptionChoice.new(value: "hyper", label: _("Hypergammon")),
        OptionChoice.new(value: "long", label: _("LongGammon")),
        OptionChoice.new(value: "egyptian", label: _("Egyptian rule"))
      ]),
        OptionDefinition.new(key: "score_limit", label: _("Match score limit (0 for one game)"), kind: :integer, default: 0),
        OptionDefinition.new(key: "doubling_cube", label: _("Doubling cube"), kind: :boolean, default: false)]
    end

    def options_error(options, player_count: nil)
      limit = normalize_options(options)["score_limit"]
      _("Enter a non-negative match score limit.") unless limit.is_a?(Integer) && limit >= 0
    end

    def replay(session, events, repository)
      @backgammon_cache ||= GameRoomReplayCache.new
      input = @backgammon_cache.public_input(session, events, repository)
      players = input.players
      options = options_from_json(session["options"])
      native = !input.public_owner.nil?
      state, accepted, history = @backgammon_cache.reduce(input, context: [options, native],
        identities: [repository, GameRoomLocalization.cache_token]) do |checkpoint, prefix|
        reduce_backgammon_input(input, checkpoint, prefix, options, native)
      end
      rows = native ? input.accepted_rows(accepted) : accepted.map { |position| input.events.fetch(position) }
      Replay.new(players: players, board: state[:board], current_player: state[:winner] ? nil : players[state[:turn]],
        winner: state[:winner], draw: false, state: state, accepted_events: rows, history: history)
    end

    private def reduce_backgammon_input(input, checkpoint, prefix, options, native)
      players, variant = input.players, options["variant"]
      state, positions, entries = checkpoint
      state ||= initial_game_state(options)
      accepted = native ? GameRoomSnapshot::Log.appending(positions) : (positions || [])
      history = native ? GameRoomSnapshot::HistoryLog.appending(entries) : (entries || [])
      history << starting_history(players) unless checkpoint
      seen = state[:seen]
      input.events.drop(prefix).each_with_index do |event, offset|
        break if state[:winner]
        key = input.event_id(event)
        actor = players[state[:turn]]
        next if seen[key] || !same_user?(actor, input.actor_of(event))
        phase = state[:phase]
        action = event["action"]
        if action == "double" && can_double?(state) && event["value"] == ""
          history << HistoryEntry.new(key: "cube:#{key}", event_id: key, actor: actor, kind: :notice,
            text: _("%{player} offers to double the stake to %{stake}.") % {player: participant_name(actor), stake: state[:cube] * 2})
          state[:phase], state[:turn] = :cube_reply, 1 - state[:turn]
        elsif phase == :cube_reply && %w[take drop].include?(action) && event["value"] == ""
          responder = state[:turn]
          state[:turn] = 1 - responder
          if action == "take"
            history << HistoryEntry.new(key: "cube:#{key}", event_id: key, actor: actor, kind: :notice,
              text: _("%{player} accepts the double.") % {player: participant_name(actor)})
            state[:cube] *= 2
            state[:cube_owner] = responder
            state[:phase] = :roll
          else
            history << HistoryEntry.new(key: "cube:#{key}", event_id: key, actor: actor, kind: :notice,
              text: _("%{player} declines the double.") % {player: participant_name(actor)})
            settle_game(state, players, variant, state[:cube], history, key)
          end
        elsif (phase == :opening && event["action"] == "opening") || (phase == :roll && event["action"] == "roll")
          next unless event["value"].to_s.match?(/\A[1-6],[1-6]\z/)
          if event["__server_random"]
            next unless GameRoomServerRandom.valid_dice_event?(event, count: 2, sides: 6)
          end
          dice = event["value"].split(",").map(&:to_i)
          if phase == :opening
            state[:turn] = dice[0] > dice[1] ? 0 : 1 unless dice.uniq.one?
          end
          history << HistoryEntry.new(key: "roll:#{key}", event_id: key, actor: actor, kind: :roll,
            text: roll_history_text(phase, players, dice, actor, state[:turn]))
          unless phase == :opening && dice.uniq.one?
            state[:dice] = dice.uniq.one? ? dice * 2 : dice
            advance(state, history, players[state[:turn]], key)
          end
        elsif phase == :move && event["action"] == "move"
          move = choices(state).find { |candidate| candidate.join(",") == event["value"] }
          next unless move
          destination = move[1]
          hit = destination.positive? && state[:board][1 - state[:turn]].fetch(25 - destination, 0) == 1
          state[:board] = BackgammonRules.apply(state[:board], state[:turn], move)
          state[:dice].delete_at(state[:dice].index(move.last))
          history << HistoryEntry.new(key: "move:#{key}", event_id: key, actor: actor, kind: :move,
            value: {backgammon_seat: state[:turn], move: move.dup.freeze, hit: hit}.freeze,
            text: move_history_text(actor, move) + (hit ? ' ' + _("The opponent's checker goes to the bar.") : ''))
          if state[:board][state[:turn]].fetch(0, 0) == state[:checker_count]
            settle_game(state, players, variant, BackgammonRules.stake(state[:board], state[:turn]) * state[:cube], history, key)
          else
            advance(state, history, players[state[:turn]], key)
          end
        else
          next
        end
        seen[key] = true
        accepted << prefix + offset
      end
      native ? [state, accepted.finish, history.finish] : [state, accepted, history]
    end

    def legal_actions(replay, actor, context: nil)
      return [] unless actionable_turn?(replay, actor)
      state = replay.state
      return dice_or_cube_actions(state) unless state[:phase] == :move
      choices(state).map { |move| {"kind" => "pawn", "action" => "move", "move" => move.join(",")} }
    end

    private def actionable_turn?(replay, actor)
      !replay.finished? && same_user?(replay.current_player, actor)
    end

    private def dice_or_cube_actions(state)
      if state[:phase] == :cube_reply
        return %w[take drop].map { |action| {"kind" => "command", "action" => action} }
      end
      actions = [{"kind" => "dice", "action" => state[:phase].to_s}]
      actions << {"kind" => "command", "action" => "double"} if can_double?(state)
      actions
    end

    def action_for(selection, replay, actor, context: nil)
      action = legal_actions(replay, actor).find do |candidate|
        candidate["action"] == selection["action"] && candidate["move"] == selection["move"]
      end
      return [:invalid, nil] unless action
      name = action["action"]
      return [:ok, event_plan(name, action["move"])] if name == "move"
      return [:ok, event_plan(name, "")] if action["kind"] == "command"
      return [:invalid, nil] unless context&.random_source
      if context.server_random
        command = GameRoomServerRandom.command(action: name, count: 2, sides: 6)
        [:ok, ActionPlan.new(events: [command])]
      else
        [:ok, event_plan(name, context.random_source.roll(count: 2, sides: 6).values.join(","))]
      end
    end

    def surface_spec(replay, viewer)
      actions = []
      if actionable_turn?(replay, viewer)
        if replay.state[:phase] == :move
          moves = choices(replay.state)
          return board_grid(replay, viewer, point_moves: moves) unless moves.empty?
        else
          actions = dice_or_cube_actions(replay.state)
        end
      end
      if actions.any? { |action| action["kind"] == "command" }
        labels = {"roll" => _("Roll the dice"), "double" => _("Offer a double"),
          "take" => _("Accept the double"), "drop" => _("Decline and concede this game")}
        items = actions.map do |action|
          name = action.fetch("action")
          GameSurfaces::PawnTrackItem.new(id: name, label: labels.fetch(name),
            action: GameSurfaces::Action.new(kind: action.fetch("kind"), name: name, source: id))
        end
        stake = replay.state[:cube]
        header = replay.state[:phase] == :cube_reply ? _("Double the stake from %{from} to %{to}.") % {from: stake, to: stake * 2} : _("Stake: %{stake}.") % {stake: stake}
        return GameSurfaces::PawnTrackSpec.new(id: id, header: header, items: items)
      end
      label = replay.finished? ? result_text(replay) : actions.empty? ? current_turn_shortcut_text(replay, viewer) : _("Roll the dice")
      item = GameSurfaces::PawnTrackItem.new(id: "status", label: label)
      activation = GameSurfaces::Action.new(kind: "dice", name: actions.first["action"], source: id) unless actions.empty?
      GameSurfaces::PawnTrackSpec.new(id: id, header: name,
        items: [item], activation_action: activation)
    end

    def history_entries_for_display(replay, viewer, surface_state: {})
      side = presentation_side(replay, viewer)
      @board_history_views ||= GameRoomHistoryViewCache.new(slots: 2)
      @board_history_views.project(replay.history, side) { |entry| displayed_history_entry(entry, side) }
    end

    def describe_event_for_display(event, repository, replay, viewer, surface_state: {})
      event_id = repository.event_id(event).to_i
      side = presentation_side(replay, viewer)
      GameRoomSnapshot.history_for_event(replay.history, event_id).filter_map do |entry|
        next if [:start, :turn, :result].include?(entry.kind)

        text = displayed_history_entry(entry, side).text
        text unless text.to_s.empty?
      end
    end

    def turn_transition_history_entry(before_replay, after_replay, event_id:)
      # The opening roll already names the starter after reading both dice.
      # Keep the shared transition for all later turns, not a second start.
      return nil if before_replay&.state&.dig(:phase) == :opening && after_replay&.state&.dig(:phase) == :move

      super
    end

    def board_grid(replay, viewer, point_moves: nil)
      side = presentation_side(replay, viewer)
      own, opponent = replay.board.values_at(side, 1 - side)
      names = replay.players.values_at(side, 1 - side).map { |player| GameRoomContent.utf8(participant_name(player)) }
      rows = [24.downto(13).to_a, (1..12).to_a].map do |points|
        points.map do |point|
          occupants = [own.fetch(point, 0), opponent.fetch(25 - point, 0)]
          pieces = occupants.each_with_index.filter_map { |count, index| "#{names[index]}, #{count}" if count.positive? }
          _("Point %{point}: %{pieces}") % {point: point, pieces: pieces.empty? ? _("empty") : pieces.join('. ')}
        end
      end
      moves = point_moves&.group_by { |from, to, _die| [from, to] }&.values&.map do |alternatives|
        move = alternatives.max_by(&:last)
        origin = move[0] == 25 ? :external : board_cell(move[0])
        destination = board_cell(move[1].zero? ? move[0] : move[1])
        GameSurfaces::GridMove.new(origin: origin, destination: destination,
          action: GameSurfaces::Action.new(kind: 'pawn', name: 'move', payload: {'move' => move.join(',')}))
      end
      GameSurfaces::GridSpec.new(width: 12, height: 2,
        header: replay.state[:dice].empty? ? _("Board") : _("Dice: %{dice}. Board.") % {dice: replay.state[:dice].join(', ')},
        cells: rows, row_origin: :top, hide_coordinates: true, move_actions: moves,
        selection_epoch: replay.accepted_events.length,
        forced_origin: point_moves&.any? { |from, _, _| from == 25 } ? :external : nil,
        clear_selection_on_error: true,
        selection_message: ->(_cell) { _("Selected.") },
        origin_error: ->(cell) { board_origin_error(replay, side, board_point(cell), point_moves) },
        destination_error: ->(origin, destination) { board_destination_error(replay, side, board_point(origin), board_point(destination), point_moves) },
        shortcuts: replay.state[:dice].empty? ? [] : [GameShortcut.new(key: "space", kind: :announcement,
          label: _("Read the dice"), message: replay.state[:dice].join(", "))])
    end

    def custom_game_shortcuts(replay, viewer)
      counts = [25, 0].map do |point|
        replay.players.zip(replay.board).map do |player, board|
          "#{GameRoomContent.utf8(participant_name(player))}, #{board.fetch(point, 0)}"
        end.join(". ")
      end
      [announcement_shortcut(key: "s", label: _("Read scores"), message: score_text(replay.players, replay.state)),
        announcement_shortcut(key: "b", label: _("Read the bar"), message: _("Bar: %{counts}.") % {counts: counts[0]}),
        announcement_shortcut(key: "z", label: _("Read borne-off checkers"), message: _("Borne off: %{counts}.") % {counts: counts[1]}),
        GameShortcut.new(key: "v", kind: :grid_preview, label: _("Inspect the board"), default_value: board_grid(replay, viewer)),
        announcement_shortcut(key: "d", label: _("Read the dice"), message: replay.state[:dice].empty? ?
          _("No dice remain to be played.") : replay.state[:dice].join(", "))]
    end

    def bot_action_score(replay, _actor, action, context: nil)
      return bot_cube_score(replay, action['action']) if %w[double take drop].include?(action['action'])
      return 0 unless action["move"]
      state = replay.state
      key = [replay.board.map(&:dup), state[:turn], state[:dice].dup, state[:point_limit]]
      if @backgammon_plan_key != key
        @backgammon_plan = BackgammonBot::TurnPlan.new(replay.board, state[:turn], state[:dice], point_limit: state[:point_limit])
        @backgammon_plan_key = key
      end
      @backgammon_plan.score(action["move"].split(",").map(&:to_i))
    end

    def participant_scores(replay)
      replay.players.zip(replay.state[:scores]).to_h
    end

    private

    def bot_cube_score(replay, action)
      state = replay.state
      side = state[:turn]
      # On refusal the offerer receives the old stake. Do not concede the
      # match when accepting still leaves a chance, or offer an empty raise.
      offerer = action == 'double' ? side : 1 - side
      match_at_stake = state[:target].positive? && state[:scores][offerer] + state[:cube] >= state[:target]
      return action == 'take' ? 2 : -5 if match_at_stake
      first_roll = BackgammonBot.last_checker_race(replay.board, offerer)
      chance = first_roll ? (side == offerer ? first_roll : 1.0 - first_roll) : bot_winning_chance(replay.board, side)
      return chance > 0.67 ? 5 : -5 if action == 'double'
      (action == 'take') == (chance >= 0.25) ? 2 : -2
    end

    def presentation_side(replay, viewer)
      replay.players.index { |player| same_user?(player, viewer) } || 0
    end

    def displayed_history_entry(entry, side)
      data = entry.value
      return entry unless entry.kind == :move && data.is_a?(Hash) && data.key?(:backgammon_seat)

      move = data.fetch(:move)
      if data.fetch(:backgammon_seat) != side
        from, to, die = move
        move = [from.between?(1, 24) ? 25 - from : from, to.between?(1, 24) ? 25 - to : to, die]
      end
      displayed = entry.dup
      displayed.text = move_history_text(entry.actor, move)
      displayed.text += ' ' + _("The opponent's checker goes to the bar.") if data.fetch(:hit)
      displayed
    end

    def initial_game_state(options)
      variant = options['variant']
      board = BackgammonRules.initial(variant)
      {board: board, point_limit: variant == 'egyptian' ? 5 : nil, checker_count: board.first.values.sum,
        turn: 0, phase: :opening, dice: [], winner: nil, points: 0, scores: [0, 0],
        target: options['score_limit'], doubling: options['doubling_cube'], cube: 1,
        cube_owner: nil, crawford: false, crawford_played: false, seen: {}}
    end

    def roll_history_text(phase, players, dice, actor, turn)
      return _("%{player} rolled %{dice}.") % {player: participant_name(actor), dice: dice.join(', ')} unless phase == :opening

      opening = players.zip(dice).map { |player, die| _("%{player} rolls %{die}.") % {player: participant_name(player), die: die} }
      opening << (dice.uniq.one? ? _("Tie. Roll again.") : _("%{player} starts.") % {player: participant_name(players[turn])})
      opening.join("\n")
    end

    def bot_winning_chance(board, side)
      pips = board.map { |pieces| pieces.sum { |point, count| point * count } }
      scale = [Math.sqrt(pips.sum) * 2, 10].max
      # Pip count is meaningful in a race; contact also depends on bars,
      # made home points and exposed checkers.
      contact = board[0].keys.max.to_i + board[1].keys.max.to_i > 25
      advantage = contact ? BackgammonBot.value(board, side) / 0.3 : pips[1 - side] - pips[side]
      (0.5 + advantage / (2.0 * scale)).clamp(0.01, 0.99)
    end

    def board_cell(point)
      raise ArgumentError, 'Only board points have grid coordinates' unless point.is_a?(Integer) && point.between?(1, 24)
      point >= 13 ? [24 - point, 0] : [point - 1, 1]
    end

    def board_point(cell)
      return 25 if cell == :external
      cell[1].zero? ? 24 - cell[0] : cell[0] + 1
    end

    def board_origin_error(replay, side, point, legal_moves)
      own = replay.board.fetch(side)
      return _("Checkers already borne off cannot be moved.") if point.zero?
      if point != 25 && own.fetch(25, 0).positive?
        return _("Return your checkers from the bar before moving another checker.")
      end
      return _("You have no checkers on the bar.") if point == 25 && own.fetch(25, 0).zero?
      return _("You have no checker on point %{point}.") % {point: point} if own.fetch(point, 0).zero?

      replay.state[:dice].uniq.map do |die|
        board_destination_error(replay, side, point, [point - die, 0].max, legal_moves)
      end.uniq.join(' ')
    end

    def board_destination_error(replay, side, from, to, legal_moves)
      if from == to
        return _("Piece selection cancelled.") unless from.between?(1, 6)

        return bearing_off_error(replay.board.fetch(side), from, replay.state[:dice]) ||
          dice_order_error(replay, side, legal_moves)
      end
      return _("Choose an entry point from 19 to 24 for your checker on the bar.") if from == 25 && to < 19
      return _("Checkers move toward lower-numbered points.") if to > from

      own, other = replay.board.values_at(side, 1 - side)
      dice = replay.state[:dice]
      if to.zero?
        message = bearing_off_error(own, from, dice)
        return message if message
      end
      if to.positive? && !dice.include?(from - to)
        return _("A single move must match one of your remaining dice: %{dice}.") % {dice: dice.join(', ')}
      end
      if to.positive? && other.fetch(25 - to, 0) >= 2
        return _("Point %{point} is blocked by %{count} opposing checkers.") % {point: to, count: other.fetch(25 - to)}
      end
      limit = replay.state[:point_limit]
      if to.positive? && limit && own.fetch(to, 0) >= limit
        return _("Point %{point} already has the maximum of %{count} checkers.") % {point: to, count: limit}
      end
      dice_order_error(replay, side, legal_moves)
    end

    def dice_order_error(replay, side, legal_moves)
      dice = replay.state[:dice]
      maximum = BackgammonRules.continuation(replay.board, side, dice, {}, replay.state[:point_limit])
      if maximum == 1 && dice.size == 2 && dice.uniq.size == 2
        return _("You must use the higher die, %{die}.") % {die: legal_moves.map(&:last).max}
      end
      _("Choose a move that lets you use as many dice as possible.")
    end

    def bearing_off_error(own, from, dice)
      if own.any? { |point, count| point > 6 && count.positive? }
        return _("Bring all your checkers into points 1 to 6 before bearing off.")
      end
      return _("None of the remaining dice can bear off this checker.") if dice.none? { |die| die >= from }
      if !dice.include?(from) && own.any? { |point, count| point > from && count.positive? }
        _("With a larger die, you must first move a checker farther from the exit.")
      end
    end

    def score_text(players, state)
      players.zip(state[:scores]).map { |player, points| "#{GameRoomContent.utf8(participant_name(player))}, #{points}" }.join(". ")
    end

    def can_double?(state)
      state[:phase] == :roll && state[:doubling] && !state[:crawford] && state[:cube] < 64 &&
        (state[:cube_owner].nil? || state[:cube_owner] == state[:turn])
    end

    def settle_game(state, players, variant, points, history, event_id)
      winner = state[:turn]
      state[:scores][winner] += points
      state[:points] = points
      actor = players[winner]
      message = n_("%{player} wins this game for %{points} point.", "%{player} wins this game for %{points} points.", points) % {player: participant_name(actor), points: points}
      message += "\n" + score_text(players, state) + '.'
      if state[:target].zero? || state[:scores][winner] >= state[:target]
        state.merge!(winner: actor, phase: :finished, dice: [])
      else
        state[:crawford_played] ||= state[:crawford]
        state[:crawford] = state[:doubling] && !state[:crawford_played] && state[:scores].include?(state[:target] - 1)
        state.merge!(board: BackgammonRules.initial(variant), turn: 0, phase: :opening, dice: [], cube: 1, cube_owner: nil)
        message += "\n" + _("Crawford game. Doubling is disabled.") if state[:crawford]
      end
      history << HistoryEntry.new(key: "game:#{event_id}", event_id: event_id, actor: actor, kind: :notice, text: message)
    end

    def choices(state)
      BackgammonRules.legal(state[:board], state[:turn], state[:dice], point_limit: state[:point_limit])
    end

    def advance(state, history, actor, event_id)
      if choices(state).empty?
        unless state[:dice].empty?
          history << HistoryEntry.new(key: "blocked:#{event_id}", event_id: event_id, actor: actor, kind: :notice,
            text: _("%{player} cannot move. The turn ends.") % {player: participant_name(actor)})
        end
        state[:turn] = 1 - state[:turn]
        state[:dice] = []
        state[:phase] = :roll
      else
        state[:phase] = :move
      end
    end

    def move_history_text(actor, move)
      from, to, = move
      player = participant_name(actor)
      if to.zero?
        _("%{player} bears off a checker from point %{point}.") % {player: player, point: from}
      elsif from == 25
        _("%{player} enters a checker from the bar on point %{point}.") % {player: player, point: to}
      else
        _("%{player} moves a checker from point %{from} to point %{to}.") % {player: player, from: from, to: to}
      end
    end
  end
end

require_relative 'generated/rulebooks/backgammon'
