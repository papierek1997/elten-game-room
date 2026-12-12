require "digest"
require_relative "card_game"
require_relative "public_event_replay"
require_relative "../lib/game_bots"
require_relative "../lib/game_turn_clock"
require_relative "../lib/poker_opponents"

require_relative "../lib/game_room_localization"

GameRoomServerRandom.register('poker', ['deal'])

module GameRoomGames
  using GameRoomLocalization::Translations
  class Poker < CardGame
    include AccountCardReplay
    include RecordedRules
    RECORDED_RULES = %w[combined_pots].freeze
    def round_pause_seconds(_replay); GameRoomRoundPause::SECONDS; end
    def round_pause_deadline(replay); replay.state[:hand_resume_at]; end
    CARD_HAND_ORDER = PLAYROOM_HAND_ORDER
    BASE_BET = 10
    def player_spatial_audio?; true; end
    VARIANTS = GameRoomLocalization.catalog_data do
      [
        OptionChoice.new(value: "holdem", label: _("Texas Hold'em")),
        OptionChoice.new(value: "draw", label: _("Five-card draw"))
      ]
    end
    DECK_OPTION = GameRoomLocalization.catalog_data do
      OptionDefinition.new(key: "deck", label: _("Poker deck"), kind: :choice, default: "full", choices: [
        OptionChoice.new(value: "full", label: _("Full deck: 52 cards")),
        OptionChoice.new(value: "nine", label: _("Short deck: 24 cards, nine through ace"))])
    end
    STRUCTURES = GameRoomLocalization.catalog_data do
      [
        OptionChoice.new(value: "no_limit", label: _("No limit")),
        OptionChoice.new(value: "pot_limit", label: _("Pot limit")),
        OptionChoice.new(value: "half_pot", label: _("Half-pot limit")),
        OptionChoice.new(value: "fixed", label: _("Fixed limit"))
      ]
    end
    BLIND_INTERVALS = GameRoomLocalization.catalog_data do
      [
        OptionChoice.new(value: "never", label: _("Never")),
        OptionChoice.new(value: "hands", label: _("After a number of hands")),
        OptionChoice.new(value: "minutes", label: _("After a number of minutes"))
      ]
    end
    DRAW_VARIANT = ->(options) { options["variant"].to_s == "draw" }
    USES_BLINDS = lambda do |options|
      options["variant"].to_s == "holdem" || options["draw_uses_blinds"] == true
    end
    INCREASES_BLINDS = lambda do |options|
      USES_BLINDS.call(options) && options["blind_interval"].to_s != "never"
    end

    def event_sound_cues(event:, before_replay:, after_replay:, history:, viewer:, random_variant:)
      return nil unless GameRoomSnapshot.includes_event?(after_replay.accepted_events, event)
      cue = betting_sound_cue(event, before_replay, after_replay)
      # A private showdown can complete on a disclosure receipt rather than
      # on the bet that requested it. Only the accepted result takes the pot.
      return cue unless Array(history).any? { |entry| entry.kind == :round_result }
      [cue, "poker_pot"].compact
    end

    def betting_sound_cue(event, before_replay, after_replay)
      action = event["action"].to_s
      return "shuffle" if action == "deal"
      return "draw" if action == "private_draw" && event["value"] == "exchange"
      if action == "exchange" && !after_replay.state[:private_cards]
        return "draw" unless GameRoomTurnClock.payload(after_replay.state, event).empty?
      end
      return nil unless %w[bet turn_timeout].include?(action) && before_replay&.state.is_a?(Hash)
      before, after = before_replay.state, after_replay.state
      player = before[:current_player]
      return nil if player == nil
      return "poker_fold" if after[:folded].to_h[player] && !before[:folded].to_h[player]
      return nil unless action == "bet"
      return "poker_all_in" if after[:all_in].to_h[player] && !before[:all_in].to_h[player]
      case GameRoomTurnClock.payload(after, event).split("|", 2).first
      when "raise" then "poker_raise"
      when "check" then "poker_check"
      when "call" then "poker_call"
      end
    end
    private :betting_sound_cue

    def notification_option_keys(_options); %w[variant deck]; end
    def session_history_capacity(options)
      values = normalize_options(options)
      unit = USES_BLINDS.call(values) ? 2 * values['small_blind'].to_i : BASE_BET
      32_768 if unit.positive? && values["starting_chips"].to_i >= 500 * unit
    end

    def id
      "poker"
    end

    def eliminated_from_game?(replay, viewer)
      player = player_key(replay.state, viewer)
      return false unless player && replay.state.fetch(:stacks, {}).key?(player)
      replay.state[:stacks][player] <= 0 && !playing_all_in?(replay.state, player)
    end

    def name
      _("Poker")
    end

    def short_description
      _("Win chips with stronger cards or bluff your opponents into folding.")
    end

    def minimum_players
      2
    end

    def maximum_players
      8
    end

    def maximum_players_for_options(options)
      values = normalize_options(options)
      return 8 unless values['deck'] == 'nine' && DRAW_VARIANT.call(values)
      values['draw_five'] ? 3 : 4
    end

    def supports_bots?
      true
    end

    def thinking_time_range; 1..600; end

    def bot_strategy
      @bot_strategy ||= GameRoomBots::HeuristicStrategy.new
    end

    def rule_sections
      generated_rule_sections
    end

    def option_definitions
      [
        OptionDefinition.new(key: "variant", label: _("Poker variant"), kind: :choice, default: "holdem", choices: VARIANTS.call),
        DECK_OPTION.call,
        OptionDefinition.new(key: "starting_chips", label: _("Starting chips"), kind: :integer, default: 1_000),
        OptionDefinition.new(key: "small_blind", label: _("Small blind"), kind: :integer, default: 5, visible_if: USES_BLINDS),
        OptionDefinition.new(key: "big_blind", label: _("Big blind"), kind: :integer, default: BASE_BET,
          visible_if: ->(_options) { false }),
        OptionDefinition.new(key: "ante", label: _("Ante in five-card draw"), kind: :integer, default: 5,
          visible_if: ->(options) { DRAW_VARIANT.call(options) && !options["draw_uses_blinds"] }),
        OptionDefinition.new(key: "draw_uses_blinds", label: _("Use blinds in five-card draw"), kind: :boolean, default: false,
          visible_if: DRAW_VARIANT),
        OptionDefinition.new(key: "betting", label: _("Betting structure"), kind: :choice, default: "no_limit", choices: STRUCTURES.call),
        OptionDefinition.new(key: "raise_cap_enabled", label: _("Limit raises per betting round"), kind: :boolean, default: false),
        OptionDefinition.new(key: "raise_cap", label: _("Maximum raises per betting round"), kind: :integer, default: 3,
          visible_if: { "raise_cap_enabled" => true }),
        OptionDefinition.new(key: "blind_interval", label: _("Increase blinds"), kind: :choice, default: "hands", choices: BLIND_INTERVALS.call,
          visible_if: USES_BLINDS),
        OptionDefinition.new(key: "blind_interval_value", label: _("Hands or minutes between blind increases"), kind: :integer, default: 5,
          visible_if: INCREASES_BLINDS),
        OptionDefinition.new(key: "blind_multiplier", label: _("Blind multiplier"), kind: :integer, default: 2,
          visible_if: INCREASES_BLINDS),
        OptionDefinition.new(key: "draw_five", label: _("Allow exchanging all five cards"), kind: :boolean, default: false,
          visible_if: DRAW_VARIANT),
        OptionDefinition.new(key: "jacks_or_better", label: _("Jacks or better is required to open draw poker"), kind: :boolean, default: false,
          visible_if: DRAW_VARIANT)
      ]
    end

    def options_error(options, player_count: nil)
      values = normalize_options(options)
      if player_count && player_count > maximum_players_for_options(values)
        return _("This poker deck and exchange setting support at most %{count} players.") % {count: maximum_players_for_options(values)}
      end
      return _("Starting chips must be from 100 to 100000.") if !values["starting_chips"].to_i.between?(100, 100_000)
      if USES_BLINDS.call(values) && (values["small_blind"].to_i < 1 || values["big_blind"].to_i < values["small_blind"].to_i)
        return _("Blinds must be positive and the big blind must not be smaller than the small blind.")
      end
      if DRAW_VARIANT.call(values) && !values["draw_uses_blinds"] && !values["ante"].to_i.between?(1, values["starting_chips"].to_i)
        return _("The ante must be positive and cannot exceed the starting stack.")
      end
      if values["raise_cap_enabled"] && !values["raise_cap"].to_i.between?(1, 10)
        return _("The raise cap must be from 1 to 10.")
      end
      if INCREASES_BLINDS.call(values) && !values["blind_interval_value"].to_i.between?(1, 100)
        return _("The blind interval must be from 1 to 100.")
      end
      if INCREASES_BLINDS.call(values) && !values["blind_multiplier"].to_i.between?(2, 10)
        return _("The blind multiplier must be from 2 to 10.")
      end
      nil
    end

    def new_game_options(options)
      values = super
      return values.merge('big_blind' => 2 * values['small_blind']) if USES_BLINDS.call(values)

      # Ante games use a fixed opening unit, not the hidden Hold'em controls.
      values.merge('big_blind' => BASE_BET, 'blind_interval' => 'never')
    end

    def option_editor_changes(_previous, current)
      return {} unless USES_BLINDS.call(current)
      return {} if current['big_blind'] == 2 * current['small_blind']
      {'big_blind' => 2 * current['small_blind']}
    end

    def normalize_options(values)
      result = super
      result.delete("deck") if result["deck"] == "full"
      result
    end

    def poker_deck(options)
      GameRoomOptionValues.read(DECK_OPTION.call, options) == "nine" ? standard_deck.select { |card| %w[9 T J Q K A].include?(playing_card_rank(card)) } : standard_deck
    end

    def options_summary(options)
      values = normalize_options(options)
      variant = VARIANTS.call.find { |choice| choice.value == values["variant"] }&.label
      structure = STRUCTURES.call.find { |choice| choice.value == values["betting"] }&.label
      stakes = if USES_BLINDS.call(values)
        _("blinds %{small}/%{big}") % { small: values["small_blind"], big: values["big_blind"] }
      else
        _("ante %{ante}") % { ante: values["ante"] }
      end
      _("%{variant}; %{chips} chips; %{stakes}; %{structure}") % {
        variant: variant, chips: values["starting_chips"], stakes: stakes, structure: structure
      }
    end

    def replay(session, events, repository)
      result = super
      # Attach the clock to this view, never to the retained rule checkpoint.
      if result.state[:hand_resume_at]
        GameRoomSessionClock.attach(result.state, session)
      else
        GameRoomTurnClock.attach_session(result.state, session)
      end
      result
    end

    def reduce_public_events(state, events, repository, session, seen, history)
      events.each_with_index do |event, index|
        break if state[:winner] != nil
        original_event = event
        event_id = repository.event_id(event)
        next if seen[event_id]
        private_step = state[:private_cards] && event['action'].start_with?('private_', 'initial_hand')
        decoded = private_step ? [event, GameRoomSessionClock.from_server(session, event['created_at'], event: event)] : GameRoomTurnClock.decode(state, event)
        next unless decoded
        event, time = decoded
        next if %w[bet exchange].include?(event["action"]) && poker_deadline_reached?(state, time)
        # Timed deals reuse the envelope's time instead of sending it twice.
        if event["action"] == "deal" && time != nil
          event = event.merge("value" => "#{event['value']}|#{time}")
        end
        previous_phase = state[:phase]
        applied = with_deck_event_history(history, state, original_event, repository) do |batch|
          apply_replay_event(state, event, session, repository, batch, time, original_event)
        end
        if applied
          if state[:phase] == :hand_complete && previous_phase != :hand_complete
            completed_at = time
            if completed_at == nil && original_event['created_at'].is_a?(Numeric)
              completed_at = GameRoomSessionClock.from_server(session, original_event['created_at'], event: original_event)
            end
            state[:hand_resume_at] = completed_at + HAND_PAUSE_SECONDS if completed_at != nil
          end
          GameRoomTurnClock.advance(state, time, running: [:betting, :exchange].include?(state[:phase])) unless state[:private_cards] && private_waiting?(state)
          yield original_event, index
          seen[event_id] = true
        end
      end
    end
    private :reduce_public_events

    def apply_replay_event(state, event, session, repository, history, time, original_event)
      # Timed payloads are normalized for the rules. Authenticate only the
      # original stored row, including when a timeout synthesizes a fold.
      actor = repository.actor_of(original_event, session)
      event_id = repository.event_id(original_event)
      case event['action']
      when 'deal' then apply_deal(state, event, actor, event_id, history)
      when 'bet' then apply_bet(state, event, actor, event_id, history)
      when 'exchange' then apply_exchange(state, event, actor, event_id, history)
      when 'turn_timeout' then apply_timeout(state, event, actor, event_id, history, time)
      else false
      end
    end

    def automatic_action(replay, actor, context: nil)
      return nil if replay.finished? || !same_user?(actor, replay.players.first)
      return { "kind" => "command", "action" => "turn_timeout" } if poker_deadline_reached?(replay.state, context&.now)
      return nil if ![:awaiting_deal, :hand_complete].include?(replay.state[:phase])
      return nil unless next_hand_ready?(replay.state, context&.now)
      { "kind" => "command", "action" => "deal" }
    end

    def automatic_action_due?(replay, actor, context: nil)
      return false if replay.finished? || !same_user?(actor, replay.players.first)
      poker_deadline_reached?(replay.state, context&.now) ||
        (replay.state[:phase] == :hand_complete && next_hand_ready?(replay.state, context&.now))
    end

    def legal_actions(replay, actor, context: nil)
      state = replay.state
      return [] if replay.finished? || !same_user?(state[:current_player], actor)
      return [] if poker_deadline_reached?(state, context&.now)
      if state[:phase] == :exchange
        maximum = state[:options]["draw_five"] ? 5 : 3
        hand = hand_for(state, actor)
        actions = [{ "kind" => "card_packet", "action" => "exchange", "cards" => "[]" }]
        1.upto(maximum) do |count|
          hand.combination(count) { |cards| actions << { "kind" => "card_packet", "action" => "exchange", "cards" => JSON.generate(cards) } }
        end
        return actions
      end
      return [] if state[:phase] != :betting
      player = player_key(state, actor)
      return [] if player == nil || state[:all_in][player] || state[:folded][player]
      betting_choices(state, player)
    end

    def betting_choices(state, player, recorded: false)
      call_amount = payable_call(state, player)
      actions = [{ "kind" => "command", "action" => call_amount.zero? ? "check" : "call", "amount" => call_amount }]
      actions << { "kind" => "command", "action" => "fold" }
      if state[:stacks][player] > call_amount && can_open_draw_betting?(state, player)
        amounts = raise_amounts(state, player, recorded: recorded)
        amounts.each do |amount|
          actions << { "kind" => "command", "action" => "raise", "amount" => amount }
        end
        if amounts.include?(state[:stacks][player])
          actions << { "kind" => "command", "action" => "all_in", "amount" => state[:stacks][player] }
        end
      end
      actions << { "kind" => "command", "action" => "all_in", "amount" => state[:stacks][player] } if state[:stacks][player] > 0 && state[:stacks][player] <= call_amount
      actions
    end
    private :betting_choices

    def payable_call(state, player)
      return 0 unless player && state[:phase] == :betting && !state[:folded][player] && !state[:all_in][player]

      (state[:current_bet] - state[:street_bets][player]).clamp(0, state[:stacks][player])
    end
    private :payable_call

    def action_for(selection, replay, actor, context: nil)
      state = replay.state
      return [:finished, nil] if replay.finished?
      if selection["kind"].to_s == "command" && selection["action"].to_s == "deal"
        return [:not_your_turn, nil] if !same_user?(actor, replay.players.first)
        return [:invalid, nil] if ![:awaiting_deal, :hand_complete].include?(state[:phase]) || context&.random_source == nil
        return [:invalid, nil] unless next_hand_ready?(state, context&.now)
        if context.server_random
          dealer = state[:dealer_index] == nil ? '{dealer}' : next_seated_index(state, state[:dealer_index])
          template = "#{state[:hand_number] + 1}|#{dealer}|{seed}"
          template += "|#{GameRoomTurnClock.logical_now(state, context)}" unless GameRoomTurnClock.enabled?(state)
          return [:ok, server_seed_plan('deal', template: GameRoomTurnClock.encode(state, template, context),
            seats: (0...state[:players].length).to_a)]
        end
        seed = card_seed(context.random_source)
        dealer = state[:dealer_index] == nil ? seed.to_i(16) % replay.players.length : next_seated_index(state, state[:dealer_index])
        value = "#{state[:hand_number] + 1}|#{dealer}|#{seed}"
        value += "|#{GameRoomTurnClock.logical_now(state, context)}" unless GameRoomTurnClock.enabled?(state)
        return [:ok, timed_poker_plan("deal", value, state, context)]
      end
      if selection["action"].to_s == "turn_timeout"
        return [:not_your_turn, nil] unless same_user?(actor, replay.players.first)
        return [:invalid, nil] unless poker_deadline_reached?(state, context&.now)
        return [:ok, timed_poker_plan("turn_timeout", state[:turn_deadline].to_s(36), state, context)]
      end
      return [:invalid, nil] if poker_deadline_reached?(state, context&.now)
      if selection["action"].to_s == "exchange"
        cards = parse_exchange_cards(selection["cards"])
        return [:invalid_exchange, nil] unless cards
        candidate = legal_actions(replay, actor, context: context).find { |item| item["action"] == "exchange" && JSON.parse(item["cards"]).sort == cards.sort }
        return [:invalid_exchange, nil] if candidate == nil
        return [:ok, timed_poker_plan("exchange", cards.join(","), state, context)]
      end
      action = selection["action"].to_s
      if action == "raise" && selection.key?("raise_by")
        player = player_key(state, actor)
        return [:invalid_bet, nil] if player == nil
        call = payable_call(state, player)
        return [:invalid_bet, nil] if selection["quoted_call"].to_i != call
        increment = Integer(selection["raise_by"].to_s, 10) rescue nil
        return [:invalid_bet, nil] if increment == nil
        amount = call + increment
      else
        amount = Integer(selection["amount"].to_s, 10) rescue 0
      end
      candidate = bet_candidate(state, actor, action, amount)
      return [:invalid_bet, nil] if candidate == nil
      amount = candidate["amount"].to_i
      [:ok, timed_poker_plan("bet", "#{action}|#{amount}", state, context)]
    rescue JSON::ParserError
      [:invalid_exchange, nil]
    end

    def hand_sorting_available?(replay, viewer)
      replay.state[:phase] == :exchange && same_user?(replay.current_player, viewer)
    end

    def surface_spec(replay, viewer)
      state = replay.state
      if state[:phase] == :exchange && same_user?(state[:current_player], viewer)
        cards = hand_for(state, viewer).sort_by { |card| playing_sort_key(card) }.map do |card|
          GameSurfaces::Card.new(id: card, label: poker_card_label(card), value: card,
            navigation_group: standard_hand_navigation_group(rank: card[0], suit: card[1]),
            sort_keys: standard_hand_sort_keys(rank: card[0], suit: card[1], position: hand_for(state, viewer).index(card)))
        end
        packet = GameSurfaces::PacketCardSpec.new(id: "poker_exchange", default_sort: default_hand_sort, sort_modes: hand_sort_modes, header: _("Choose cards to exchange"),
          packet_tip: _("Press Shift+Enter to select or unselect the current card for exchange."),
          activation_tip: _("Press Enter to exchange the current card or the selected cards."),
          cards: cards, action_name: "exchange", allow_packet: true, empty_label: _("No cards"),
          hand_order: hand_for(state, viewer).dup, hand_epoch: [viewer, state[:hand_number]].join(":"))
        stand_pat = GameSurfaces::CommandPanelSpec.new(commands: [
          GameSurfaces::Command.new(id: "exchange", label: _("Keep all cards"), enabled: true, payload: { "cards" => "[]" })
        ])
        return GameSurfaces::CompositeSpec.new(parts: [
          GameSurfaces::SurfacePart.new(id: "stand_pat", surface: stand_pat),
          GameSurfaces::SurfacePart.new(id: "exchange", surface: packet)
        ])
      end
      items = legal_actions(replay, viewer).map.with_index do |action, index|
        label = betting_action_label(action, state, viewer)
        GameSurfaces::PawnTrackItem.new(id: "poker_action_#{index}", label: label,
          action: GameSurfaces::Action.new(kind: action["kind"], name: action["action"], payload: action.reject { |key, _| %w[kind action].include?(key) }, source: "poker_actions"))
      end
      if items.empty?
        label = if replay.finished?
          result_text(replay)
        elsif [:awaiting_deal, :hand_complete].include?(state[:phase])
          _("Waiting for the next deal.")
        else
          _("Waiting for %{player}") % { player: participant_name(state[:current_player]) }
        end
        items << GameSurfaces::PawnTrackItem.new(id: "status", label: label)
      end
      GameSurfaces::PawnTrackSpec.new(id: "poker_actions", header: _("Poker actions"), items: items, empty_label: _("No action is available"))
    end

    def participant_scores(replay)
      replay.state[:stacks].dup
    end

    def participant_status(replay, participant, connected: true)
      player = player_key(replay.state, participant)
      return super { _("all in") } if player && playing_all_in?(replay.state, player)
      return super { _("out") } if player != nil && replay.state[:stacks][player].to_i <= 0
      super
    end

    def custom_game_shortcuts(replay, viewer)
      state = replay.state
      actions = legal_actions(replay, viewer)
      shortcuts = []
      check_call = actions.find { |action| %w[check call].include?(action["action"]) }
      shortcuts << GameShortcut.new(key: "c", label: _("check or call"), kind: :action, action_kind: "command", action_name: check_call["action"], payload: { "amount" => check_call["amount"] }) if check_call
      %w[fold all_in].each do |action_name|
        action = actions.find { |candidate| candidate["action"] == action_name }
        next if action == nil

        key = action_name == "fold" ? "f" : "a"
        shortcuts << GameShortcut.new(key: key, label: action_name == "fold" ? _("fold") : _("go all in"), kind: :action, action_kind: "command", action_name: action_name, payload: { "amount" => action&.fetch("amount", 0) })
      end
      raises = actions.select { |action| action["action"] == "raise" }
      if !raises.empty?
        player = player_key(state, viewer)
        call = payable_call(state, player)
        limits = raise_limits(state, player)
        minimum, maximum = limits.begin - call, limits.end - call
        prompt = _("Raise by:")
        shortcuts << GameShortcut.new(key: "r", label: _("raise"), kind: :number_input, prompt: prompt,
          action_kind: "command", action_name: "raise", value_key: "raise_by", allowed_values: minimum..maximum,
          default_value: minimum, payload: { "quoted_call" => call })
      end
      shortcuts + information_shortcuts(state, viewer)
    end

    def bot_observation(replay, actor)
      state = replay.state
      { "variant" => state[:options]["variant"], "phase" => state[:phase], "current_player" => state[:current_player],
        "own_cards" => hand_for(state, actor), "community" => state[:community], "pot" => state[:contributions].values.sum,
        "stacks" => state[:stacks], "folded" => state[:folded], "current_bet" => state[:current_bet] }
    end

    def bot_action_score(replay, actor, action, context: nil)
      state = replay.state
      return poker_exchange_value(state, actor, JSON.parse(action["cards"]), exchanges: poker_public_exchanges(replay)) if action["action"] == "exchange"
      return -0.001 if action["action"] == "fold"
      ranges = poker_public_ranges(replay)
      pot = state[:contributions].sum { |_, chips| [chips, state[:contributions][actor] + state[:stacks][actor]].min }.to_f
      call = [[state[:current_bet] - state[:street_bets][actor], 0].max, state[:stacks][actor]].min
      paid = action["amount"].to_i
      contributions = state[:contributions].merge(actor => state[:contributions][actor] + paid)
      case action["action"]
      # Checking keeps our share of the existing pot. Comparing a raise with
      # zero incorrectly rewarded virtually any positive-equity hand for betting.
      when "check", "call" then poker_pot_expectation(state, actor, contributions, ranges) - paid
      when "raise", "all_in"
        return poker_pot_expectation(state, actor, contributions, ranges) - paid if paid <= call
        raise_by = paid - call
        risk = 0.12 * raise_by * raise_by / [pot + current_big_blind(state), 1].max
        poker_raise_expectation(state, actor, paid, ranges, pot: pot, raise_by: raise_by) - risk
      else 0
      end
    end

    def move_error(status)
      case status
      when :invalid_bet then _("That betting action is not available now.")
      when :invalid_exchange then _("You cannot exchange that set of cards.")
      else super
      end
    end

    def move_error_for(status, selection: nil, replay: nil, actor: nil)
      return super if replay == nil || selection == nil || ![:invalid_bet, :invalid_exchange].include?(status)
      state = replay.state
      return move_error(:not_your_turn) if !same_user?(state[:current_player], actor)
      player = player_key(state, actor)
      return super if player == nil
      if status == :invalid_exchange
        return _("It is not the card-exchange stage.") if state[:phase] != :exchange
        cards = parse_exchange_cards(selection["cards"])
        return move_error(status) unless cards
        maximum = state[:options]["draw_five"] ? 5 : 3
        return _("You may exchange at most %{count} cards.") % { count: maximum } if cards.length > maximum
        return _("Select each card only once, from your own hand.")
      end
      return _("You have no chips left to bet.") if state[:stacks][player].to_i <= 0
      call = payable_call(state, player)
      if selection.key?("raise_by") && selection["quoted_call"].to_i != call
        return _("The call amount has changed to %{amount}. Choose your raise again.") % { amount: call }
      end
      if %w[raise all_in].include?(selection["action"].to_s)
        return _("No opponent has chips left to call a raise.") unless opponent_can_respond?(state, player)
        if state[:options]["raise_cap_enabled"] && state[:raises] >= state[:options]["raise_cap"].to_i
          return _("The raise limit for this betting round has been reached.")
        end
        return _("You do not have enough chips to raise after calling.") if state[:stacks][player] <= call
        return _("Opening the betting requires a pair of jacks or better.") if !can_open_draw_betting?(state, player)
        limits = raise_limits(state, player)
        return _("Betting has not reopened for you; you cannot raise again yet.") if limits == nil
        return _("Raise by %{minimum} to %{maximum} above the call.") % { minimum: limits.begin - call, maximum: limits.end - call }
      end
      super
    end

    def describe_event(event, repository, replay, viewer)
      id = repository.event_id(event).to_i
      values = []
      GameRoomSnapshot.history_for_event(replay.history, id).each do |entry|
        if entry.kind == :deal
          values << entry.text
          unless replay.state[:private_cards]
            cards = dealt_cards_for(replay.state, viewer, entry.key)
            values << dealt_cards_text(cards) unless cards.empty?
          end
        elsif FORCED_BETS.include?(entry.field.to_s) && same_user?(entry.actor, viewer)
          values << forced_bet_text(entry.field.to_s, nil, entry.value)
        elsif entry.key.start_with?("stage:") && event['action'] == 'deal'
          next
        else
          values << entry.text
        end
      end
      if event['action'] == 'initial_hand' && replay.state[:private_cards] && same_user?(replay.state[:private_viewer], viewer) &&
          same_user?(repository.actor_of(event), viewer) && GameRoomSnapshot.includes_event?(replay.accepted_events, event)
        draw = replay.state[:private_draws].to_h[event.fetch('__server_pool', {})['draw_id']]
        if draw && draw[:initial] && same_user?(draw[:player], viewer)
          cards = dealt_cards_for(replay.state, viewer, "deal:#{replay.state[:hand_number]}")
          values << dealt_cards_text(cards) unless cards.empty?
        end
      end
      values.empty? ? nil : values
    end

    def turn_announcement(replay, viewer)
      if replay && !replay.finished? && [:betting, :exchange].include?(replay.state[:phase]) &&
          same_user?(replay.current_player, viewer)
        return _("Your move.")
      end
      super
    end

    private

    # During private delivery and a five-card exchange even a live hand
    # can have no cards. Only settlement ends the player's claim on the pot.
    def playing_all_in?(state, player)
      state[:all_in][player] && ![:hand_complete, :finished].include?(state[:phase])
    end

    FORCED_BETS = %w[small_blind big_blind ante].freeze
    HAND_PAUSE_SECONDS = GameRoomRoundPause::SECONDS

    def parse_exchange_cards(value)
      cards = JSON.parse(value.to_s)
      cards if cards.is_a?(Array) && cards.all? { |card| card.is_a?(String) }
    rescue JSON::ParserError
      nil
    end

    def next_hand_ready?(state, now)
      return true if state[:phase] != :hand_complete || !state[:hand_resume_at]
      return true if state[:round_pause_released]
      (now || GameRoomSessionClock.for_state(state)).to_f >= state[:hand_resume_at]
    end

    def forced_bet_text(kind, player, amount)
      if player == nil
        case kind
        when 'small_blind' then _("You pay the small blind: %{amount}.") % {amount: amount}
        when 'big_blind' then _("You pay the big blind: %{amount}.") % {amount: amount}
        else _("You pay ante: %{amount}.") % {amount: amount}
        end
      else
        case kind
        when 'small_blind' then _("%{player} pays the small blind: %{amount}.") % {player: player, amount: amount}
        when 'big_blind' then _("%{player} pays the big blind: %{amount}.") % {player: player, amount: amount}
        else _("%{player} pays ante: %{amount}.") % {player: player, amount: amount}
        end
      end
    end

    def dealt_cards_for(state, viewer, deal_key)
      player = player_key(state, viewer)
      return [] unless player && deal_key == "deal:#{state[:hand_number]}" && !state[:exchanged].to_h[player]
      cards = state[:hands][player].to_a
      return [] if cards.any? { |card| GameRoomPrivateCardLedger.hidden?(card) }
      cards.sort_by { |card| playing_sort_key(card) }
    end

    def dealt_cards_text(cards)
      _("Cards in hand: %{cards}.") % {cards: cards.map { |card| poker_card_label(card) }.join(', ')}
    end

    def timed_poker_plan(action, value, state, context)
      event_plan(action, GameRoomTurnClock.encode(state, value, context))
    end

    def poker_deadline_reached?(state, now)
      [:betting, :exchange].include?(state[:phase]) && GameRoomTurnClock.expired?(state, now)
    end

    def apply_timeout(state, event, actor, id, history, time)
      return false unless same_user?(actor, state[:players].first) && poker_deadline_reached?(state, time)
      return false unless /\A[0-9a-z]+\z/.match?(event["value"].to_s) && event["value"].to_i(36) == state[:turn_deadline]
      player = state[:current_player]
      if state[:phase] == :betting
        return apply_bet(state, event.merge("value" => "fold|0"), player, id, history)
      end
      # All-in still has the right to a showdown: a missed exchange means
      # standing pat, never forfeiting the committed chips or playing cards.
      if state[:all_in][player]
        return apply_exchange(state, event.merge("value" => ""), player, id, history)
      end
      # Unlike a betting fold, this happens after betting has already closed.
      # Any unmatched excess belongs to its bettor, not to a forfeited pot.
      matched = state[:contributions].reject { |other, _| other == player }.values.max.to_i
      excess = [state[:contributions][player] - matched, 0].max
      state[:contributions][player] -= excess
      state[:stacks][player] += excess
      state[:street_bets][player] = [state[:street_bets][player] - excess, 0].max
      state[:folded][player] = true
      history << HistoryEntry.new(key: "bet:#{id}", text: betting_history(player, "fold", 0, state, state[:current_bet]),
        event_id: id, actor: player, kind: :game)
      if contenders(state).one?
        award_uncontested(state, contenders(state).first, id, history)
      else
        advance_exchange(state, player, id, history)
      end
      true
    end

    def initial_state(players, options)
      chips = options["starting_chips"].to_i
      { players: players, options: options, stacks: players.to_h { |player| [player, chips] },
        phase: :awaiting_deal, hand_number: 0, dealer_index: nil, current_player: nil,
        hands: players.to_h { |player| [player, []] }, deck: [], community: [], seed: nil,
        folded: {}, all_in: {}, acted: {}, acted_at_bet: {}, exchanged: {}, draw_discards: [], recycle: 0, street: 0, current_bet: 0, min_raise: options["big_blind"].to_i,
        street_bets: players.to_h { |player| [player, 0] }, contributions: players.to_h { |player| [player, 0] },
        raises: 0, hand_started_at: 0, tournament_started_at: 0, winner: nil }
    end

    def apply_deal(state, event, actor, id, history)
      return false if !same_user?(actor, state[:players].first) || ![:awaiting_deal, :hand_complete].include?(state[:phase])
      hand_text, dealer_text, seed, timestamp_text = event["value"].to_s.split("|", 4)
      hand_number, dealer, timestamp = Integer(hand_text, 10), Integer(dealer_text, 10), Integer(timestamp_text, 10)
      expected = state[:dealer_index] == nil ? '{dealer}' : next_seated_index(state, state[:dealer_index])
      template = "#{state[:hand_number] + 1}|#{expected}|{seed}"
      template += "|#{timestamp}" unless GameRoomTurnClock.enabled?(state)
      return false unless GameRoomServerRandom.valid_text_seed_event?(event, template: template,
        seats: (0...state[:players].length).to_a, clock: GameRoomTurnClock.enabled?(state))
      return false if hand_number != state[:hand_number] + 1 || seed !~ /\A[0-9a-f]{32}\z/ || timestamp < 0
      seated = seated_players(state)
      return false if seated.length < 2 || !seated.include?(state[:players][dealer])
      previous_blinds = [current_small_blind(state), current_big_blind(state)]
      if state[:hand_resume_at]
        completed_at = state[:hand_resume_at] - HAND_PAUSE_SECONDS
        gap = [timestamp - completed_at, 0].max
        state[:blind_paused_seconds] = state[:blind_paused_seconds].to_i + gap
      end
      deck = shuffled_cards(poker_deck(state[:options]), seed)
      count = state[:options]["variant"] == "holdem" ? 2 : 5
      hands = state[:players].to_h { |player| [player, []] }
      cursor = dealer
      (seated.length * count).times do
        cursor = next_seated_index(state, cursor)
        hands[state[:players][cursor]] << deck.shift
      end
      state.update(hand_number: hand_number, dealer_index: dealer, hands: hands, deck: deck, community: [], seed: seed,
        folded: {}, all_in: {}, acted: {}, acted_at_bet: {}, exchanged: {}, draw_discards: [], recycle: 0, street: 0, current_bet: 0,
        min_raise: current_big_blind(state), street_bets: state[:players].to_h { |player| [player, 0] },
        contributions: state[:players].to_h { |player| [player, 0] }, raises: 0, hand_started_at: timestamp,
        tournament_started_at: state[:tournament_started_at].to_i.zero? ? timestamp : state[:tournament_started_at])
      state.delete(:hand_resume_at)
      state[:min_raise] = current_big_blind(state)
      payments = []
      if state[:options]["variant"] == "draw" && !state[:options]["draw_uses_blinds"]
        seated.each do |player|
          paid = commit_chips(state, player, [state[:options]["ante"].to_i, state[:stacks][player]].min, street: false)
          payments << [player, 'ante', paid] if paid > 0
        end
        state[:phase] = :betting
        state[:current_player] = first_actionable_after_dealer(state)
      else
        if seated.length == 2
          small_index = dealer
          big_index = next_seated_index(state, dealer)
        else
          small_index = next_seated_index(state, dealer)
          big_index = next_seated_index(state, small_index)
        end
        small_paid = commit_chips(state, state[:players][small_index], [current_small_blind(state), state[:stacks][state[:players][small_index]]].min)
        big_paid = commit_chips(state, state[:players][big_index], [current_big_blind(state), state[:stacks][state[:players][big_index]]].min)
        payments << [state[:players][small_index], 'small_blind', small_paid]
        payments << [state[:players][big_index], 'big_blind', big_paid]
        state[:current_bet] = state[:street_bets].values.max
        state[:phase] = :betting
        state[:current_player] = state[:players][next_actionable_index(state, big_index)]
      end
      history << HistoryEntry.new(key: "deal:#{hand_number}", text: _("Round %{hand}. Dealer: %{dealer}.") % { hand: hand_number, dealer: participant_name(state[:players][dealer]) }, event_id: id, actor: actor, kind: :deal)
      if (state[:options]["variant"] != "draw" || state[:options]["draw_uses_blinds"]) && previous_blinds != [current_small_blind(state), current_big_blind(state)]
        history << HistoryEntry.new(key: "forced_bets:#{id}", text: _("Blinds increase to %{small} and %{big}.") % { small: current_small_blind(state), big: current_big_blind(state) }, event_id: id, actor: '', kind: :game)
      end
      payments.each do |player, kind, amount|
        history << HistoryEntry.new(key: "forced_bet:#{id}:#{kind}:#{player.downcase}", text: forced_bet_text(kind, participant_name(player), amount),
          event_id: id, actor: player, kind: :game, field: kind, value: amount)
      end
      stage_history(state, id, history, state[:options]["variant"] == "draw" ? _("First betting round.") : _("Preflop. First betting round."))
      progress_after_action(state, state[:players][dealer], id, history) if betting_complete?(state) && !state[:private_cards]
      true
    rescue ArgumentError
      false
    end

    def apply_bet(state, event, actor, id, history)
      return false if state[:phase] != :betting || !same_user?(state[:current_player], actor)
      action, amount_text = event["value"].to_s.split("|", 2)
      amount = Integer(amount_text.to_s, 10) rescue nil
      return false if amount == nil
      player = player_key(state, actor)
      # Existing tables can contain an overcall recorded as a raise or all-in.
      # Honour the actual commitment; its uncalled portion cannot win any pot.
      candidate = bet_candidate(state, actor, action, amount, recorded: true)
      return false if candidate == nil
      paid = 0
      previous_bet = state[:current_bet]
      previous_call = [[previous_bet - state[:street_bets][player], 0].max, state[:stacks][player]].min
      previous_pot = state[:contributions].values.sum
      case action
      when "fold"
        state[:folded][player] = true
      when "check"
      when "call"
        paid = commit_chips(state, player, candidate["amount"].to_i)
      when "raise", "all_in"
        paid = commit_chips(state, player, candidate["amount"].to_i)
        if state[:street_bets][player] > state[:current_bet]
          increase = state[:street_bets][player] - state[:current_bet]
          state[:current_bet] = state[:street_bets][player]
          if increase >= state[:min_raise]
            state[:min_raise] = increase
            state[:raises] += 1
            state[:acted] = {}
          end
        end
      end
      state[:all_in][player] = true if state[:stacks][player].zero?
      state[:acted][player] = true
      (state[:acted_at_bet] ||= {})[player] = state[:current_bet]
      history << HistoryEntry.new(key: "bet:#{id}", text: betting_history(player, action, paid, state, previous_bet), event_id: id, actor: actor, kind: :game,
        field: 'poker_bet', value: {'action' => action, 'call' => previous_call, 'paid' => paid, 'pot' => previous_pot,
          'raise_by' => [state[:street_bets][player] - previous_bet, 0].max, 'hand' => state[:hand_number], 'street' => state[:street]})
      progress_after_action(state, player, id, history)
      true
    end

    def apply_exchange(state, event, actor, id, history)
      return false if state[:phase] != :exchange || !same_user?(state[:current_player], actor)
      player = player_key(state, actor)
      cards = event["value"].to_s.split(",").reject(&:empty?)
      maximum = state[:options]["draw_five"] ? 5 : 3
      return false if cards.length > maximum || cards.uniq.length != cards.length || cards.any? { |card| !state[:hands][player].include?(card) }
      # Previously discarded cards may be shuffled when the deck runs out.
      # Keep this player's own discards aside until their replacement is complete.
      state[:draw_discards] ||= []
      if state[:deck].length < cards.length
        state[:recycle] = state[:recycle].to_i + 1
        state[:deck].concat(shuffled_cards(state[:draw_discards], "#{state[:seed]}:draw:#{state[:recycle]}"))
        state[:draw_discards] = []
      end
      return false if state[:deck].length < cards.length
      replacements = state[:deck].shift(cards.length)
      cards.each { |card| state[:hands][player].delete_at(state[:hands][player].index(card)) }
      state[:hands][player].concat(replacements)
      state[:draw_discards].concat(cards)
      state[:exchanged][player] = true
      text = cards.empty? ? _("%{player} keeps all cards.") % { player: participant_name(player) } : n_("%{player} exchanged %{count} card.", "%{player} exchanged %{count} cards.", cards.length) % { player: participant_name(player), count: cards.length }
      history << HistoryEntry.new(key: "exchange:#{id}", text: text, event_id: id, actor: actor, kind: :game)
      advance_exchange(state, player, id, history)
      true
    end

    def advance_exchange(state, player, id, history)
      next_player = next_pending_exchange(state, player)
      if next_player == nil
        start_betting_street(state, 1)
        stage_history(state, id, history, _("Second betting round."))
        showdown(state, id, history) if betting_complete?(state)
      else
        state[:current_player] = next_player
      end
    end

    def progress_after_action(state, actor, event_id, history)
      live = contenders(state)
      if live.length == 1
        award_uncontested(state, live.first, event_id, history)
        return
      end
      if betting_complete?(state)
        if state[:options]["variant"] == "draw"
          if state[:street].zero?
            state[:phase] = :exchange
            state[:exchanged] = {}
            state[:current_player] = next_pending_exchange(state, state[:players][state[:dealer_index]])
            stage_history(state, event_id, history, _("Card exchange."))
          else
            showdown(state, event_id, history)
          end
        elsif state[:street] < 3
          advance_community_street(state, event_id, history)
        else
          showdown(state, event_id, history)
        end
      else
        state[:current_player] = state[:players][next_actionable_index(state, player_index(state[:players], actor))]
      end
    end

    def advance_community_street(state, event_id, history)
      reveal_community(state, event_id, history)
      start_betting_street(state, state[:street] + 1)
      run_out_if_needed(state, event_id, history)
    end

    def start_betting_street(state, street)
      state[:phase] = :betting
      state[:street] = street
      state[:current_bet] = 0
      state[:street_bets] = state[:players].to_h { |player| [player, 0] }
      state[:acted] = {}
      state[:acted_at_bet] = {}
      state[:raises] = 0
      state[:min_raise] = current_big_blind(state)
      state[:current_player] = first_actionable_after_dealer(state)
    end

    def stage_history(state, event_id, history, text)
      history << HistoryEntry.new(key: "stage:#{event_id}:#{state[:phase]}:#{state[:street]}",
        text: text, event_id: event_id, actor: "", kind: :game)
    end

    def reveal_community(state, event_id, history)
      state[:deck].shift
      count = state[:street].zero? ? 3 : 1
      cards = state[:deck].shift(count)
      state[:community].concat(cards)
      label = [_("Flop"), _("Turn"), p_("poker", "River")].fetch(state[:street])
      history << HistoryEntry.new(key: "stage:#{event_id}:community:#{state[:street] + 1}",
        text: _("%{stage}: %{cards}.") % { stage: label, cards: cards.map { |card| poker_card_label(card) }.join(", ") },
        event_id: event_id, actor: "", kind: :game)
    end

    def run_out_if_needed(state, event_id, history)
      return if actionable_players(state).length > 1
      while state[:street] < 3
        reveal_community(state, event_id, history)
        state[:street] += 1
      end
      showdown(state, event_id, history)
    end

    def betting_complete?(state)
      actionable = actionable_players(state)
      return true if actionable.empty?
      return true if actionable.one? && state[:street_bets][actionable.first] >= state[:current_bet]
      actionable.all? { |player| state[:acted][player] && state[:street_bets][player] == state[:current_bet] }
    end

    def showdown(state, event_id, history)
      eligible = contenders(state)
      ranks = eligible.to_h { |player| [player, hand_rank(hand_for(state, player) + state[:community])] }
      contributions, refund = settle_uncalled_chips(state)
      pots = side_pots(contributions, eligible, combine: state[:options]["combined_pots"])
      payouts = Hash.new(0)
      eligible.each do |player|
        cards = hand_for(state, player).sort_by { |card| playing_sort_key(card) }.map { |card| poker_card_label(card) }.join(', ')
        history << HistoryEntry.new(key: "showdown_hand:#{event_id}:#{player.downcase}",
          text: _("%{player} had %{cards}: %{hand}.") % {player: participant_name(player), cards: cards, hand: showdown_hand_text(ranks[player], [])},
          event_id: event_id, actor: player, kind: :game, field: 'poker_showdown',
          value: {'hand' => state[:hand_number], 'category' => ranks[player].first, 'variant' => state[:options]['variant']})
      end
      messages = []
      pots.each_with_index do |pot, index|
        winners = pot[:eligible].select { |player| ranks.key?(player) }
        best = winners.map { |player| ranks[player] }.max
        winners.select! { |player| ranks[player] == best }
        share, remainder = pot[:amount].divmod(winners.length)
        winners.each { |player| payouts[player] += share }
        extra_chip = winners.sort_by do |player|
          (player_index(state[:players], player) - state[:dealer_index].to_i - 1) % state[:players].length
        end.take(remainder)
        extra_chip.each { |player| payouts[player] += 1 }
        pot_name = index.zero? ? _("main pot") : _("side pot %{number}") % { number: index }
        messages << _("%{pot} is split between %{players}.") % { pot: pot_name, players: winners.map { |player| participant_name(player) }.join(", ") } if winners.length > 1
        winners.each do |player|
          amount = share + (extra_chip.include?(player) ? 1 : 0)
          peers = pot[:eligible].reject { |other| other == player }.map { |other| ranks[other] }
          deciding = deciding_card_text(ranks[player], peers)
          messages << if pots.length == 1 && winners.length == 1
            _("%{player} wins the whole pot: %{amount}%{deciding}.") % {player: participant_name(player), amount: amount, deciding: deciding}
          else
            _("%{player} wins %{amount} from the %{pot}%{deciding}.") % {player: participant_name(player), amount: amount, pot: pot_name, deciding: deciding}
          end
        end
      end
      messages << refund if refund
      payouts.each { |player, amount| state[:stacks][player] += amount }
      history << HistoryEntry.new(key: "showdown:#{event_id}", text: messages.join("\n"), event_id: event_id, actor: "", kind: :round_result)
      complete_hand(state, event_id, history)
    end

    def award_uncontested(state, player, event_id, history)
      contributions, refund = settle_uncalled_chips(state)
      amount = contributions.values.sum
      state[:stacks][player] += amount
      won = _("%{player} receives %{amount} from the pot; all other players folded.") % { player: participant_name(player), amount: amount }
      history << HistoryEntry.new(key: "pot:#{event_id}", text: [won, refund].compact.join("\n"), event_id: event_id, actor: player, kind: :round_result)
      complete_hand(state, event_id, history)
    end

    def complete_hand(state, event_id, history)
      remaining = seated_players(state)
      if remaining.length <= 1
        state[:winner] = remaining.first
        state[:phase] = :finished
        state[:current_player] = nil
        history << result_history(event_id: event_id, winner: state[:winner])
      else
        state[:phase] = :hand_complete
        state[:current_player] = nil
      end
    end

    def commit_chips(state, player, amount, street: true)
      paid = [[amount.to_i, 0].max, state[:stacks][player]].min
      state[:stacks][player] -= paid
      state[:street_bets][player] += paid if street
      state[:contributions][player] += paid
      state[:all_in][player] = true if state[:stacks][player].zero?
      paid
    end

    def bet_candidate(state, actor, action, amount, recorded: false)
      player = player_key(state, actor)
      return nil if player == nil || state[:phase] != :betting || !same_user?(state[:current_player], actor) || state[:folded][player] || state[:all_in][player]
      if action == "raise"
        limits = raise_limits(state, player, recorded: recorded)
        return nil if limits == nil || !limits.cover?(amount) || !can_open_draw_betting?(state, player)
        return { "action" => action, "amount" => amount }
      end
      betting_choices(state, player, recorded: recorded).find do |item|
        item["action"] == action && item.fetch("amount", 0).to_i == amount
      end
    end

    def opponent_can_respond?(state, player)
      state[:players].any? { |other| other != player && !state[:folded][other] && !state[:all_in][other] &&
        state[:stacks][other].to_i.positive? && !state[:hands][other].to_a.empty? }
    end

    # Humans may use any integer in this interval, not just the bot's sample bets.
    def raise_limits(state, player, recorded: false)
      return nil unless recorded || opponent_can_respond?(state, player)
      return nil if state[:options]["raise_cap_enabled"] && state[:raises] >= state[:options]["raise_cap"].to_i
      last_bet = (state[:acted_at_bet] || {})[player] || state[:street_bets][player]
      return nil if state[:acted][player] && state[:current_bet] - last_bet < state[:min_raise]
      call_amount = payable_call(state, player)
      available = state[:stacks][player] - call_amount
      return nil if available <= 0
      minimum = [state[:min_raise], available].min
      pot = state[:contributions].values.sum + call_amount
      maximum = case state[:options]["betting"]
      when "fixed" then [current_big_blind(state), available].min
      when "half_pot" then [[pot / 2, minimum].max, available].min
      when "pot_limit" then [[pot, minimum].max, available].min
      else available
      end
      minimum = maximum if state[:options]["betting"] == "fixed"
      return nil if maximum < minimum
      (call_amount + minimum)..(call_amount + maximum)
    end

    def raise_amounts(state, player, recorded: false)
      limits = raise_limits(state, player, recorded: recorded)
      return [] if limits == nil
      call = payable_call(state, player)
      pot = state[:contributions].values.sum + call
      [limits.begin, call + pot / 2, call + pot, limits.end].map { |amount| [[amount, limits.begin].max, limits.end].min }.uniq.sort
    end

    def settle_uncalled_chips(state)
      contributions = state[:contributions]
      (player, largest), runner_up = contributions.max_by(2) { |_, amount| amount }
      excess = largest - (runner_up&.last || 0)
      return [contributions, nil] if excess.zero?
      state[:stacks][player] += excess
      message = _("%{player} gets back %{amount} in uncalled chips.") % {player: participant_name(player), amount: excess}
      [contributions.merge(player => largest - excess), message]
    end

    def side_pots(contributions, eligible, combine: true)
      levels = contributions.values.select(&:positive?).uniq.sort
      previous = 0
      levels.each_with_object([]) do |level, pots|
        contributors = contributions.keys.select { |player| contributions[player] >= level }
        amount = (level - previous) * contributors.length
        previous = level
        candidates = contributors & eligible
        next if amount.zero?
        if candidates.empty? && !pots.empty?
          # All contenders of a side pot can time out during the exchange.
          # Their matched chips are dead money, not chips to erase.
          pots.last[:amount] += amount
        elsif combine && pots.last && pots.last[:eligible] == candidates
          # A folded player's lower contribution does not create another
          # side pot. Divide once, so an odd chip is not awarded twice.
          pots.last[:amount] += amount
        elsif !candidates.empty?
          pots << { amount: amount, eligible: candidates }
        end
      end
    end

    def hand_rank(cards)
      return [0] if cards.length < 5
      return five_card_rank(cards) if cards.length == 5

      # Evaluate the best five directly. Sampling used to evaluate all 21
      # five-card subsets of seven cards, making more stable equity costly.
      ranks = cards.map { |card| rank_index(card) }
      counts = ranks.tally
      values = counts.keys.sort.reverse
      flush = cards.group_by { |card| card[1] }.values.find { |suit| suit.length >= 5 }
      if flush
        flush_values = flush.map { |card| rank_index(card) }.sort.reverse
        high = poker_straight_high(flush_values)
        return [8, high] if high
      end
      quads = values.find { |rank| counts[rank] == 4 }
      return [7, quads, (values - [quads]).first] if quads
      trips = values.select { |rank| counts[rank] >= 3 }
      pair = (values - trips.first(1)).find { |rank| counts[rank] >= 2 }
      return [6, trips.first, pair] if trips.any? && pair
      return [5, *flush_values.first(5)] if flush
      high = poker_straight_high(values)
      return [4, high] if high
      return [3, trips.first, *(values - trips.first(1)).first(2)] if trips.any?
      pairs = values.select { |rank| counts[rank] >= 2 }
      return [2, *pairs.first(2), (values - pairs.first(2)).first] if pairs.length >= 2
      return [1, pairs.first, *(values - pairs).first(3)] if pairs.any?
      [0, *values.first(5)]
    end

    def poker_straight_high(values)
      run, previous = 0, nil
      values.each do |value|
        run = previous && previous == value + 1 ? run + 1 : 1
        return value + 4 if run == 5
        previous = value
      end
      3 if [12, 3, 2, 1, 0].all? { |rank| values.include?(rank) }
    end

    def five_card_rank(cards)
      ranks = cards.map { |card| rank_index(card) }
      counts = ranks.tally
      groups = counts.map { |rank, count| [count, rank] }.sort.reverse
      flush = cards.map { |card| card[1] }.uniq.length == 1
      unique = ranks.uniq.sort
      straight = unique == [0, 1, 2, 3, 12] || (unique.length == 5 && unique.each_cons(2).all? { |left, right| right == left + 1 })
      high_straight = straight ? (unique == [0, 1, 2, 3, 12] ? 3 : unique.max) : nil
      return [8, high_straight] if straight && flush
      return [7, groups[0][1], groups[1][1]] if groups[0][0] == 4
      return [6, groups[0][1], groups[1][1]] if groups.map(&:first).take(2) == [3, 2]
      return [5, *ranks.sort.reverse] if flush
      return [4, high_straight] if straight
      return [3, groups[0][1], *groups.drop(1).map(&:last).sort.reverse] if groups[0][0] == 3
      return [2, *groups.select { |count, _| count == 2 }.map(&:last).sort.reverse, groups.find { |count, _| count == 1 }[1]] if groups.count { |count, _| count == 2 } == 2
      return [1, groups[0][1], *groups.drop(1).map(&:last).sort.reverse] if groups[0][0] == 2
      [0, *ranks.sort.reverse]
    end

    def hand_name(rank)
      [_('high card'), _('one pair'), _('two pairs'), _('three of a kind'), _('straight'), _('flush'), _('full house'), _('four of a kind'), _('straight flush')][rank.to_a[0].to_i]
    end

    def best_combination_text(cards)
      ranks = cards.to_a.map { |card| rank_index(card) }
      return _("You have no cards.") if ranks.empty?

      rank = if cards.length >= 5
        hand_rank(cards)
      else
        groups = ranks.tally.map { |value, count| [count, value] }.sort.reverse
        pairs = groups.count { |count, _value| count >= 2 }
        category = if groups[0][0] >= 4
          7
        elsif groups[0][0] >= 3
          3
        elsif pairs >= 2
          2
        elsif pairs == 1
          1
        else
          0
        end
        [category, groups[0][1]]
      end
      return _("You have no combination.") if rank[0].to_i.zero?
      important = combination_values(rank)
      return hand_name(rank) if important.empty?

      _("%{hand}: %{values}.") % {
        hand: hand_name(rank),
        values: important.map { |value| rank_label(value) }.join(", ")
      }
    end

    def showdown_hand_text(rank, peers)
      values = combination_values(rank)
      values = rank[1, 1] if rank[0] == 5
      text = values.empty? ? hand_name(rank) : _("%{hand}: %{values}") % { hand: hand_name(rank), values: values.map { |value| rank_label(value) }.join(", ") }
      text + deciding_card_text(rank, peers)
    end

    def deciding_card_text(rank, peers)
      values = combination_values(rank)
      values = rank[1, 1] if rank[0] == 5
      runner_up = peers.compact.max
      if runner_up && rank[0] == runner_up[0] && (rank <=> runner_up) == 1
        difference = (1...[rank.length, runner_up.length].min).find { |i| rank[i] != runner_up[i] }
        if difference && difference > values.length
          return _("; deciding card: %{card}") % { card: rank_label(rank[difference]) }
        end
      end
      ""
    end

    def combination_values(rank)
      case rank.to_a[0].to_i
      when 8, 7, 4, 3, 1, 0 then rank.to_a[1, 1].to_a
      when 6, 2 then rank.to_a[1, 2].to_a
      else []
      end
    end

    def rank_label(index)
      rank = %w[2 3 4 5 6 7 8 9 T J Q K A][index.to_i]
      standard_card_name(rank)
    end

    def rank_index(card)
      %w[2 3 4 5 6 7 8 9 T J Q K A].index(card.to_s[0]) || 0
    end

    def poker_public_ranges(replay)
      source = GameRoomParticipantDecisionEvents.for(replay)
      cache_key = [source.object_id, source.size, replay.history.object_id, replay.history.size, replay.state[:options]['variant']]
      return @poker_public_ranges if @poker_public_ranges_replay.equal?(replay) && @poker_public_ranges_key == cache_key
      events = source.is_a?(Array) ? source : source.to_a
      start = events.rindex { |event| event["action"] == "deal" }
      events = events[(start + 1)..] if start
      ranges = Hash.new(0)
      ranges[:pressure] = {}
      ranges[:decisions] = {}
      bets = poker_current_bets(replay.history, events)
      events.each do |event|
        next unless event["action"] == "bet"
        name = event["value"].to_s.split("|", 2).first
        data = bets[event['id'] || event['__id']]
        aggressive = data ? data['raise_by'].positive? : %w[raise all_in].include?(name)
        if aggressive
          player = event['actor']
          ranges[player] += 1
          ranges[:pressure][player] = [ranges[:pressure].fetch(player, 0), data ? data['raise_by'].fdiv([data['pot'], 1].max) : 0.0].max
        end
        # The price of an accepted call is public too. Keep at most one
        # bounded aggregate per street, not an ever-growing action tree.
        next unless data && replay.state[:options]['variant'] == 'holdem'
        calls = !aggressive && %w[call all_in].include?(name) && data['paid'].positive?
        next unless aggressive || calls
        streets = ranges[:decisions][event['actor']] ||= {}
        row = streets[data['street']] ||= {raises: 0, calls: 0, pressure: 0.0, call_price: 0.0}
        if aggressive
          row[:raises] = [row[:raises] + 1, 3].min
          row[:pressure] = [row[:pressure], data['raise_by'].fdiv([data['pot'], 1].max)].max
        else
          row[:calls] = [row[:calls] + 1, 3].min
          row[:call_price] = [row[:call_price], data['paid'].fdiv([data['pot'] + data['paid'], 1].max)].max
        end
      end
      ranges[:exchanges] = poker_public_exchanges(replay) if replay.state[:options]["variant"] == "draw"
      ranges[:profiles] = GameRoomPokerOpponents.profiles(replay.history)
      @poker_public_ranges_key, @poker_public_ranges = cache_key, ranges
      @poker_public_ranges_replay = replay
      ranges
    end

    def poker_current_bets(history, events)
      # Only the current hand needs exact bet sizes. The longer, bounded
      # opponent profile below still learns from earlier hands.
      if history.is_a?(GameRoomSnapshot::HistoryLog) && history.owned? && history.ordered
        return events.each_with_object({}) do |event, bets|
          next unless event['action'] == 'bet'
          id = event['id'] || event['__id']
          next unless id
          entry = history.for_event(id.to_i).reverse_each.find { |row| row.field == 'poker_bet' && row.event_id == id }
          bets[id] = entry.value if entry
        end
      end
      # Raw recordings and corrections are not necessarily ordered. Walk
      # them once, preserving the last entry for an ID, never once per bet.
      history.each_with_object({}) { |row, bets| bets[row.event_id] = row.value if row.field == 'poker_bet' }
    end

    def poker_public_exchanges(replay)
      events = GameRoomParticipantDecisionEvents.for(replay)
      return {} unless events
      # Only a sealed log is safe to reuse; a replacement, projected roster or
      # mutable historical edit must not reuse observations from another deal.
      sealed = events.is_a?(GameRoomSnapshot::EventLog) && events.owned?
      timed = GameRoomTurnClock.enabled?(replay.state)
      return @exchange_counts if sealed && @exchange_events.equal?(events) && @exchange_timed == timed
      # Only the announced NUMBER of exchanged cards is usable by opponents.
      # A timeout's forced stand-pat is not a voluntary hint of hand strength.
      counts = []
      events.reverse_each do |event|
        break if event["action"] == "deal"
        next unless event["action"] == "exchange"
        payload = GameRoomTurnClock.payload(replay.state, event)
        counts << [event["actor"], payload.empty? ? 0 : payload.count(',') + 1]
      end
      result = counts.reverse.to_h.freeze
      @exchange_events, @exchange_counts, @exchange_timed = events, result, timed if sealed
      result
    end

    def poker_raise_expectation(state, actor, paid, ranges, pot:, raise_by:)
      opponents = contenders(state) - [actor]
      pressure = raise_by.to_f / [pot + raise_by, 1].max
      rates = opponents.to_h do |player|
        profile = GameRoomPokerOpponents.profile(ranges.fetch(:profiles), player, street:state[:street], pressure:pressure)
        [player, state[:all_in][player] ? 0.0 : GameRoomPokerOpponents.fold_probability(profile, pressure, ranges.fetch(player, 0))]
      end
      # Some rivals may fold while others call. Dead chips stay in the pot,
      # but a folded hypothetical hand cannot keep beating us at showdown.
      GameRoomPokerOpponents.responders(opponents, rates).sum do |calling, chance|
        contributions = state[:contributions].merge(actor => state[:contributions][actor] + paid)
        calling.each do |player|
          extra = [state[:street_bets][actor] + paid - state[:street_bets][player], state[:stacks][player]].min
          contributions[player] += [extra, 0].max
        end
        chance * (poker_pot_expectation(state, actor, contributions, ranges, eligible: [actor] + calling) - paid)
      end
    end

    def poker_pot_expectation(state, actor, contributions, ranges, eligible: contenders(state))
      cap = contributions[actor]
      previous = 0
      contributions.values.uniq.sort.sum do |level|
        next 0.0 if level > cap
        amount = (level - previous) * contributions.count { |_, chips| chips >= level }
        previous = level
        candidates = eligible.select { |player| contributions[player] >= level }
        amount * poker_equity(state, actor, opponents: candidates - [actor], ranges: ranges)
      end
    end

    def poker_equity(state, actor, opponents: nil, ranges: {})
      own = hand_for(state, actor)
      board = state[:community]
      all_opponents = contenders(state) - [actor]
      opponents ||= all_opponents
      return 1.0 if opponents.empty?
      key = [actor, own, board, all_opponents, state[:options]["variant"], ranges].inspect
      key += ':nine' if state[:options]["deck"] == "nine"
      if @poker_equity_key == key
        return poker_sample_equity(opponents)
      end
      # Identity and the order of cards in the displayed hand cannot change
      # card odds. The same worlds also survive a change in public weights.
      sample_key = [own.sort, board.sort, all_opponents.length, state[:options].values_at('variant', 'deck')]
      # This change models Hold'em calls. Keep draw poker's existing worlds
      # and exchange-conditioned policy, rather than guessing its earlier hand.
      if state[:options]['variant'] == 'draw'
        sample_key = [actor, own, board, all_opponents, state[:options].values_at('variant', 'deck')]
      end
      worlds = poker_equity_worlds(state, own, board, all_opponents, sample_key)
      strengths = {}
      @poker_samples = worlds.map.with_index do |(own_rank, rivals), index|
        weighted = all_opponents.each_with_index.to_h do |player, seat|
          rank, cards = rivals.fetch(seat)
          decisions = ranges.fetch(:decisions, {}).fetch(player, {})
          weight = if decisions.empty?
            strength = poker_range_strengths(worlds, board, state[:street], state[:options]['variant'], strengths)[index][seat]
            profile = GameRoomPokerOpponents.profile(ranges.fetch(:profiles, {}), player, street:state[:street])
            GameRoomPokerOpponents.range_weight(profile, ranges.fetch(player, 0), strength,
              pressure: ranges.fetch(:pressure, {}).fetch(player, 0))
          else
            decisions.reduce(1.0) do |product, (street, evidence)|
              # A preflop call is interpreted on the preflop cards, never
              # using a pair/straight that appeared on a later street.
              strength = poker_range_strengths(worlds, board, street, state[:options]['variant'], strengths)[index][seat]
              profile = GameRoomPokerOpponents.profile(ranges.fetch(:profiles, {}), player,
                street:street, pressure:evidence[:call_price])
              product * GameRoomPokerOpponents.range_weight(profile, evidence[:raises], strength, pressure:evidence[:pressure]) *
                GameRoomPokerOpponents.call_weight(profile, evidence[:calls], strength, evidence[:call_price])
            end.clamp(0.05, 20.0)
          end
          if state[:options]['variant'] == 'draw'
            exchanged = ranges.fetch(:exchanges, {})[player]
            weight *= poker_exchange_evidence_weight(rank, exchanged) unless exchanged == nil
          end
          [player, [rank, weight]]
        end
        [own_rank, weighted]
      end
      @poker_equity_key = key
      @poker_subset_equities = {}
      poker_sample_equity(opponents)
    end

    def poker_equity_worlds(state, own, board, all_opponents, sample_key)
      return @poker_worlds if @poker_worlds_key == sample_key
      random = Random.new(Digest::SHA256.hexdigest(sample_key.inspect).to_i(16))
      unknown = poker_deck(state[:options]) - own - board
      worlds = Array.new(state[:options]['variant'] == 'holdem' ? 256 : 64) do
        sample = unknown.dup
        # Partial Fisher-Yates, independent of the actual deal seed and hands.
        needed = state[:options]["variant"] == "holdem" ? 5 - board.length + all_opponents.length * 2 : all_opponents.length * 5
        needed.times do |index|
          other = index + random.rand(sample.length - index)
          sample[index], sample[other] = sample[other], sample[index]
        end
        simulated_board = state[:options]["variant"] == "holdem" ? board + sample.shift(5 - board.length) : []
        own_rank = hand_rank(own + simulated_board)
        rivals = all_opponents.map do |_player|
          cards = sample.shift(state[:options]["variant"] == "holdem" ? 2 : 5)
          rank = hand_rank(cards + simulated_board)
          [rank, cards]
        end
        [own_rank, rivals]
      end
      @poker_worlds_key, @poker_worlds = sample_key, worlds
      worlds
    end

    def poker_range_strengths(worlds, board, street, variant, cache)
      cache[street] ||= begin
        visible = variant == 'holdem' ? board.first([0, 3, 4, 5].fetch(street)) : []
        ranks = worlds.map do |_own, rivals|
          rivals.map do |rank, cards|
            if variant == 'holdem' && visible.empty?
              values = cards.map { |card| rank_index(card) }
              [values.sum / 24.0 + (values.uniq.length == 1 ? 0.45 : 0), 1.0].min
            else
              variant == 'holdem' ? hand_rank(cards + visible) : rank
            end
          end
        end
        if variant == 'draw'
          ranks.map { |seats| seats.map { |rank| [rank[0] / 3.0, 1.0].min } }
        elsif visible.empty?
          ranks
        else
          # Percentiles distinguish kickers even when a paired/straight board
          # gives every possible hand the same category. Ties share a midpoint.
          ranks.transpose.map do |column|
            weaker = 0
            percentiles = column.tally.sort.to_h do |rank, count|
              value = (weaker + count * 0.5) / column.length
              weaker += count
              [rank, value]
            end
            column.map { |rank| percentiles.fetch(rank) }
          end.transpose
        end
      end
    end

    def poker_sample_equity(opponents)
      @poker_subset_equities ||= {}
      return @poker_subset_equities[opponents] if @poker_subset_equities.key?(opponents)
      weighted_wins = 0.0
      weights = 0.0
      @poker_samples.each do |own, rivals|
        entries = opponents.map { |player| rivals.fetch(player) }
        weight = entries.reduce(1.0) { |product, entry| product * entry[1] }
        comparison = entries.map { |entry| own <=> entry[0] }
        weighted_wins += weight / (1 + comparison.count(0)) unless comparison.include?(-1)
        weights += weight
      end
      @poker_subset_equities[opponents.dup.freeze] = weighted_wins / weights
    end

    def poker_exchange_value(state, actor, discards, exchanges: {})
      own = hand_for(state, actor)
      opponents = contenders(state).reject { |player| same_user?(player, actor) }
      maximum = state[:options]["draw_five"] ? 5 : 3
      short = state[:options]["deck"] == "nine"
      dealt = state[:hands].count { |_, hand| !hand.empty? }
      crowded = (short ? 24 : 52) - 5 * dealt < 5 + maximum * opponents.size
      # A missed exchange by an all-in player is public stand-pat, but not a
      # voluntary indication of strength. It still changes the simulated stock.
      forced = opponents.select { |p| state[:exchanged].to_h[p] && !exchanges.key?(p) }
      key = [actor, own, opponents, state[:options]["draw_five"], exchanges].inspect
      key += ':nine' if short
      key += forced.inspect unless forced.empty?
      if crowded
        order = state[:players].rotate(state[:dealer_index].to_i + 1).select { |p| p == actor || opponents.include?(p) }
        key += [dealt, order].inspect
      end
      if @exchange_plan_key != key
        random = Random.new(Digest::SHA256.hexdigest(key).to_i(16))
        unknown = poker_deck(state[:options]) - own
        @exchange_samples = Array.new(96) do
          if crowded
            stock = GameRoomRandom.shuffle(unknown, random: random)
            stock.shift(5 * (dealt - opponents.size - 1)) # unseen folded hands stay out
            next poker_crowded_exchange_sample(stock, order, actor, maximum, exchanges, forced, random)
          end
          sample = unknown.dup
          sample.length.times do |index|
            other = index + random.rand(sample.length - index)
            sample[index], sample[other] = sample[other], sample[index]
          end
          # With ample stock this joint sample can deal independent,
          # disjoint positions to everyone without recycling.
          draw = sample.shift(5)
          hands = Array.new(opponents.length) { sample.shift(5) }
          weight = 1.0
          ranks = hands.each_with_index.map do |hand, index|
            discard, evidence = poker_sample_exchange(hand, opponents[index], maximum, exchanges, forced)
            weight *= evidence
            five_card_rank((hand - discard) + sample.shift(discard.size))
          end
          [draw, ranks, weight]
        end
        @exchange_scores = {}
        @exchange_outcomes = {}
        @exchange_reference = poker_model_discards(own, maximum).sort
        @exchange_plan_key = key
      end
      @exchange_scores[discards.sort] ||= begin
        outcomes = poker_exchange_outcomes(own, discards)
        reference = poker_exchange_outcomes(own, @exchange_reference)
        total = @exchange_samples.sum { |sample| sample[2] }
        mean = outcomes.each_with_index.sum { |value, i| value * @exchange_samples[i][2] } / total
        difference = outcomes.zip(reference).map { |value, prior| value - prior }
        delta = difference.each_with_index.sum { |value, i| value * @exchange_samples[i][2] } / total
        # Paired uncertainty on the SAME worlds: an improvement smaller than
        # its sampling noise should not break a sensible standard exchange.
        # This is a conservative heuristic, not a confidence guarantee and
        # not additional samples. A clear improvement still beats the prior.
        variance = difference.each_with_index.sum do |value, i|
          @exchange_samples[i][2]**2 * (value - delta)**2
        end / total**2
        mean - Math.sqrt(variance) + (discards.sort == @exchange_reference ? 0.0001 : 0.0) - discards.length * 0.00001
      end
    end

    def poker_exchange_outcomes(own, discards)
      discards = discards.sort
      @exchange_outcomes[discards] ||= @exchange_samples.map do |draw, opponents, _weight, future|
        if future
          draw, fixed, symbolic = (future[:by_count][discards.size] ||= poker_exchange_continuation(future, discards.size))
          opponents = opponents + fixed + symbolic.map do |hand|
            five_card_rank(hand.map { |card| card.is_a?(Integer) ? discards.fetch(card) : card })
          end
        end
        rank = five_card_rank((own - discards) + draw.first(discards.length))
        comparisons = opponents.map { |opponent| rank <=> opponent }
        comparisons.include?(-1) ? 0.0 : 1.0 / (1 + comparisons.count(0))
      end
    end

    def poker_sample_exchange(hand, player, maximum, exchanges, forced)
      return [[], 1.0] if forced.include?(player)
      preferred = poker_model_discards(hand, maximum)
      return [preferred, 1.0] unless exchanges.key?(player)
      count = exchanges.fetch(player)
      [poker_model_exchange_count(hand, count, preferred), count == preferred.size ? 3.0 : 0.5]
    end

    # Mirror the accepted deal: exhaust the stock, shuffle ONLY earlier
    # players' discards, then release the current player's discarded cards.
    def poker_exchange_draw(stock, muck, count, random)
      if stock.size < count
        stock.concat(GameRoomRandom.shuffle(muck, random: random))
        muck.clear
      end
      stock.shift(count)
    end

    def poker_crowded_exchange_sample(stock, order, actor, maximum, exchanges, forced, random)
      at = order.index(actor)
      hands = (order - [actor]).to_h { |p| [p, stock.shift(5)] }
      prior, later, muck, weight = [], [], [], 1.0
      order.each_with_index do |player, i|
        next if i == at
        hand = hands.fetch(player)
        discard, evidence = poker_sample_exchange(hand, player, maximum, exchanges, forced)
        weight *= evidence
        kept = hand - discard
        if i < at
          prior << five_card_rank(kept + poker_exchange_draw(stock, muck, discard.size, random))
          muck.concat(discard)
        else
          later << [kept, discard]
        end
      end
      return [poker_exchange_draw(stock, muck, maximum, random), prior, weight] if later.empty?
      [nil, prior, weight, {stock: stock, muck: muck, later: later, seed: random.rand(1 << 30), by_count: {}}]
    end

    # Only the number discarded determines the subsequent draw positions.
    # Slots stand for our discarded cards; a later rival may draw them, but
    # neither that rival nor we can immediately receive our own discards.
    def poker_exchange_continuation(world, count)
      random = Random.new(world[:seed])
      stock, muck = world[:stock].dup, world[:muck].dup
      draw = poker_exchange_draw(stock, muck, count, random)
      muck.concat((0...count).to_a)
      fixed, symbolic = [], []
      world[:later].each do |kept, discard|
        hand = kept + poker_exchange_draw(stock, muck, discard.size, random)
        hand.any?(Integer) ? symbolic << hand : fixed << five_card_rank(hand)
        muck.concat(discard)
      end
      [draw, fixed, symbolic]
    end

    def poker_model_exchange_count(hand, count, preferred)
      # Keep paired/high cards longest if an observed count differs from the
      # simple model's preferred count. Does not inspect private discards.
      groups = hand.group_by { |card| rank_index(card) }
      rest = (hand - preferred).sort_by { |card| [groups[rank_index(card)].length, rank_index(card)] }
      (preferred + rest).first(count)
    end

    def poker_exchange_evidence_weight(rank, count)
      # Approximate public evidence after a draw; keeping all five usually
      # signals a made hand but can still be a bluff. Never a hard constraint.
      case count
      when 0 then rank[0] >= 4 ? 3.0 : 0.5
      when 1 then rank[0] >= 2 ? 2.0 : 1.0
      when 2 then rank[0] >= 3 ? 2.0 : 1.0
      when 3 then rank[0] >= 1 ? 1.5 : 1.0
      else 1.0
      end
    end

    def poker_model_discards(hand, maximum)
      rank = five_card_rank(hand)
      return [] if rank[0] >= 4
      groups = hand.group_by { |card| rank_index(card) }
      if groups.values.any? { |cards| cards.length >= 2 }
        return groups.values.select { |cards| cards.length == 1 }.flatten.first(maximum)
      end
      flush = hand.group_by { |card| card[-1] }.values.find { |cards| cards.length == 4 }
      return hand - flush if flush
      values = groups.keys
      (-1..8).each do |low|
        straight = (low..(low + 4)).map { |value| value == -1 ? 12 : value }
        keep = hand.select { |card| straight.include?(rank_index(card)) }
        return hand - keep if keep.length == 4
      end
      hand.sort_by { |card| rank_index(card) }.first([maximum, 3].min)
    end

    def can_open_draw_betting?(state, player)
      return true if state[:options]["variant"] != "draw" || !state[:options]["jacks_or_better"]
      return true if state[:street].to_i > 0 || state[:current_bet].to_i > 0

      rank = hand_rank(hand_for(state, player))
      rank[0].to_i > 1 || (rank[0].to_i == 1 && rank[1].to_i >= rank_index("JC"))
    end

    def information_shortcuts(state, viewer)
      player = player_key(state, viewer)
      cards = hand_for(state, viewer).sort_by { |card| playing_sort_key(card) }
      board = state[:community]
      # Investments remain in the last hand for I/history; a paid pot is no longer on the table.
      pot = [:hand_complete, :finished].include?(state[:phase]) ? 0 : state[:contributions].values.sum
      result = [
        announcement_shortcut(key: "s", label: _("read your stack"), message: _("Your stack: %{chips}.") % { chips: state[:stacks][player].to_i }),
        GameShortcut.new(key: "s", modifiers: [:shift], label: _("read other stacks"), kind: :announcement, message: stack_text(state, viewer)),
        announcement_shortcut(key: "v", label: _("read the call amount"), message: _("To call: %{amount}.") % { amount: payable_call(state, player) }),
        announcement_shortcut(key: "d", label: _("read your cards"), message: cards.empty? ? _("You have no cards.") : cards.map { |card| poker_card_label(card) }.join(", "), hand_id: 'poker_exchange'),
        announcement_shortcut(key: "e", label: _("read visible table cards"), message: board.empty? ? _("No community cards are visible.") : board.map { |card| poker_card_label(card) }.join(", ")),
        announcement_shortcut(key: "p", label: _("read the pot"), message: _("Pot: %{amount}.") % { amount: pot }),
        announcement_shortcut(key: "i", label: _("read your total investment"), message: _("You have invested %{amount} in this hand.") % { amount: state[:contributions][player].to_i }),
        announcement_shortcut(key: "h", label: _("read active and folded players"), message: active_text(state)),
        announcement_shortcut(key: "g", label: _("read your best combination"), message: cards.empty? ? _("You have no cards.") : best_combination_text(cards + board)),
        announcement_shortcut(key: "l", label: _("read the blinds"), message: _("Blinds: %{small} and %{big}.") % { small: current_small_blind(state), big: current_big_blind(state) })
      ]
      draw = state[:options]["variant"] == "draw"
      1.upto(draw ? 5 : 7) do |number|
        card = draw || number <= 2 ? cards[number - 1] : board[number - 3]
        result << announcement_shortcut(key: number.to_s, label: _("read card %{number}") % { number: number },
          hand_id: draw ? "poker_exchange" : nil, hand_position: draw ? number : nil,
          message: card == nil ? _("No card in position %{number}.") % { number: number } : poker_card_label(card))
      end
      result
    end

    def betting_action_label(action, state, viewer)
      case action["action"]
      when "check" then _("Check")
      when "call" then _("Call %{amount}") % { amount: action["amount"] }
      when "fold" then _("Fold")
      when "raise"
        player = player_key(state, viewer)
        call = payable_call(state, player)
        _("Raise by %{raise}; total payment %{amount}") % { raise: action["amount"] - call, amount: action["amount"] }
      when "all_in" then _("All in; %{amount}") % { amount: action["amount"] }
      else action["action"]
      end
    end

    def betting_history(player, action, amount, state, previous_bet = nil)
      case action
      when "fold" then _("%{player} folds.") % { player: participant_name(player) }
      when "check" then _("%{player} checks.") % { player: participant_name(player) }
      when "call" then _("%{player} calls %{amount}.") % { player: participant_name(player), amount: amount }
      when "raise" then _("%{player} raises by %{increase}.") % { player: participant_name(player), increase: state[:street_bets][player] - (previous_bet || state[:current_bet]) }
      when "all_in" then _("%{player} is all in for %{amount}.") % { player: participant_name(player), amount: amount }
      end
    end

    def blind_level(state)
      return 0 if state[:options]["blind_interval"] == "never"
      return 0 if state[:options]["blind_interval_value"].to_i.zero?
      return [state[:hand_number].to_i - 1, 0].max / state[:options]["blind_interval_value"].to_i if state[:options]["blind_interval"] == "hands"
      elapsed = [state[:hand_started_at].to_i - state[:tournament_started_at].to_i - state[:blind_paused_seconds].to_i, 0].max
      elapsed / (state[:options]["blind_interval_value"].to_i * 60)
    end

    def current_small_blind(state)
      current_blind(state, "small_blind")
    end

    def current_big_blind(state)
      current_blind(state, "big_blind")
    end

    def current_blind(state, key)
      nominal = state[:options][key].to_i
      multiplier = state[:options]["blind_multiplier"].to_i
      level = blind_level(state)
      return nominal if nominal.zero? || level.zero? || multiplier == 1
      return nominal * (level.odd? ? -1 : 1) if multiplier == -1
      return nominal * multiplier**level if multiplier.zero?

      # Keep all reachable nominal blinds exact. Beyond this exponent even
      # 2**limit exceeds the immutable chip pool (and the initial blind), so
      # every possible stack is already all-in. A timestamp is not a licence
      # to allocate a multiplier raised to billions of digits on every replay.
      pool = state[:options]["starting_chips"].to_i * state[:players].length
      limit = [pool, nominal.abs, 1].max.bit_length + 1
      bounded = [[level, -limit].max, limit].min
      # Historical hidden settings can have negative levels/multipliers.
      # Preserve their sign; an equally bounded negative power is still less
      # than one chip, just like the original economically unreachable value.
      if multiplier.negative? && bounded.odd? != level.odd?
        bounded += bounded.positive? ? -1 : 1
      end
      nominal * multiplier**bounded
    end

    def player_key(state, actor)
      state[:players].find { |player| same_user?(player, actor) }
    end

    def hand_for(state, actor)
      player = player_key(state, actor)
      player == nil ? [] : state[:hands][player]
    end

    def seated_players(state)
      state[:players].select { |player| state[:stacks][player].to_i > 0 }
    end

    def contenders(state)
      state[:players].select do |player|
        !state[:hands][player].to_a.empty? && !state[:folded][player]
      end
    end

    def actionable_players(state)
      contenders(state).reject { |player| state[:all_in][player] }
    end

    def next_seated_index(state, index)
      cursor = index.to_i
      state[:players].length.times do
        cursor = (cursor + 1) % state[:players].length
        return cursor if state[:stacks][state[:players][cursor]].to_i > 0
      end
      cursor
    end

    def next_actionable_index(state, index)
      cursor = index.to_i
      state[:players].length.times do
        cursor = (cursor + 1) % state[:players].length
        return cursor if actionable_players(state).include?(state[:players][cursor])
      end
      cursor
    end

    def first_actionable_after_dealer(state)
      state[:players][next_actionable_index(state, state[:dealer_index])]
    end

    def next_pending_exchange(state, actor)
      index = player_index(state[:players], actor)
      state[:players].length.times do
        index = (index + 1) % state[:players].length
        player = state[:players][index]
        return player if contenders(state).include?(player) && !state[:exchanged][player]
      end
      nil
    end

    def playing_sort_key(card)
      standard_hand_sort_keys(rank: card[0], suit: card[1], position: 0).fetch('colour')
    end

    def poker_card_label(card)
      _("%{rank} of %{suit}") % { rank: standard_card_name(card.to_s[0]), suit: standard_card_name(card.to_s[1]) }
    end

    def stack_text(state, viewer)
      replay = Replay.new(state: state)
      out = state[:players].to_h { |p| [p, eliminated_from_game?(replay, p)] }
      score_announcement_order(state[:players], state[:stacks], eliminated: out).reject { |player| same_user?(player, viewer) }.map { |player| _("%{player}: %{chips}") % { player: participant_name(player), chips: state[:stacks][player] } }.join("; ")
    end

    def active_text(state)
      return private_status_text(state) if state[:private_cards] && private_waiting?(state)

      names = ->(players) { players.empty? ? _("None") : players.map { |p| participant_name(p) }.join(", ") }
      active = contenders(state)
      folded = state[:players].select { |p| state[:folded][p] }
      _("In: %{active}; folded: %{folded}.") % { active: names.call(active), folded: names.call(folded) }
    end
  end
end

require_relative 'poker_private'
GameRoomGames::Poker.prepend(GameRoomGames::PokerPrivate)
require_relative 'generated/rulebooks/poker'
