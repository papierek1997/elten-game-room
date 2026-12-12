require_relative "belote_cards"
require_relative "belote_settlement"
require_relative "belote_bot"

module GameRoomGames
  using GameRoomLocalization::Translations
  module BeloteBidding
    LABELS = {
      pass: "Pass", clubs: "clubs", diamonds: "diamonds", hearts: "hearts", spades: "spades"
    }.freeze

    def legal_actions(replay, actor, context: nil)
      state = replay.state
      if state[:phase] == :playing
        ordinary = super
        declarations = ordinary.filter_map do |action|
          action.merge('choice_id' => 'meld') if can_declare_card?(state, actor, action.fetch('card'))
        end
        return ordinary.concat(declarations)
      end
      return super unless state[:phase] == :bidding
      return [] unless same_user?(state[:current_player], actor)

      bid_choices(state).map do |choice|
        {"kind" => "command", "action" => "belote_bid", "choice" => choice.to_s}
      end
    end

    def action_for(selection, replay, actor, context: nil)
      return super unless selection["action"] == "belote_bid"
      return [:invalid, nil] unless legal_actions(replay, actor, context: context)
        .any? { |bid| bid.all? { |key, value| selection[key] == value } }

      plan = event_plan("belote_bid", selection["choice"])
      return private_secure_plan(plan, replay.state, actor) if replay.state[:private_cards]

      [:ok, plan]
    end

    protected

    def coinchee?(state)
      state.fetch(:options, {})["variant"] == "coinchee"
    end

    def two_stage_deal?(state)
      !coinchee?(state) || state.fetch(:options, {})['coinchee_two_stage'] == true
    end

    def bid_label(choice)
      return _('Double') if choice == :double
      return _('Redouble') if choice == :redouble
      return _(LABELS.fetch(choice)) if choice.is_a?(Symbol)

      points, suit = choice.split(":")
      "#{points}, #{_(LABELS.fetch(suit.to_sym))}"
    end

    def bidding_header(state)
      unless coinchee?(state)
        return _('Choose trumps. Turned-up card: %{card}.') % {card: playing_card_label(state.fetch(:upcard))}
      end

      return _('Coinchée. Choose a bid or pass.') unless state[:contract]

      _('%{contract}. Multiplier: %{multiplier}. Choose your bid.') % {
        contract: bid_label("#{state[:contract]}:#{state[:trump]}"), multiplier: state[:multiplier]}
    end

    def coinchee_choices(state)
      choices = [:pass]
      taker = state[:taker]
      if taker
        same_team = unit_for(state, state[:current_player]) == unit_for(state, taker)
        choices << :double if !same_team && state[:multiplier] == 1
        choices << :redouble if same_team && state[:multiplier] == 2
      end
      if state[:multiplier] == 1
        first = state[:contract] ? state[:contract] + 10 : 80
        first.step(160, 10) do |points|
          BeloteRules::SUITS.each { |suit| choices << "#{points}:#{suit}" }
        end
      end
      choices
    end

    def apply_coinchee_bid(state, choice)
      case choice
      when :pass
        state[:passes] += 1
        if state[:taker] && state[:passes] == 3
          if two_stage_deal?(state)
            complete_belote_deal(state)
          else
            state[:phase], state[:current_player] = :playing, first_player(state)
          end
          return
        elsif !state[:taker] && state[:passes] == 4
          state[:phase], state[:current_player] = :round_complete, nil
          return
        end
      when :double, :redouble
        state[:multiplier] *= 2
        state[:passes] = 0
      else
        points, suit = choice.split(":")
        state[:contract], state[:trump], state[:taker] = points.to_i, suit.to_sym, state[:current_player]
        state[:passes] = 0
      end
      state[:current_player] = next_player(state, state[:current_player])
    end

    def bid_choices(state)
      return coinchee_choices(state) if coinchee?(state)

      BeloteRules.bid_choices(BeloteCards.decode(state.fetch(:upcard)).first, state.fetch(:passes))
    end

    def apply_extra_card_event(state, event, session, repository, history)
      return apply_meld(state, event, session, repository, history) if event["action"] == "belote_meld"
      return super unless event["action"] == "belote_bid"
      return false unless state[:phase] == :bidding

      actor = repository.actor_of(event, session)
      return false unless same_user?(state[:current_player], actor)

      choice = bid_choices(state).find { |bid| bid.to_s == event["value"] }
      return false unless choice

      if coinchee?(state)
        name = GameRoomContent.utf8(participant_name(state[:current_player]))
        message = choice == :pass ? _('%{player} passes.') % {player: name} : "#{name}: #{bid_label(choice)}."
        add_history(history, event, repository, :bid, message, actor: actor)
        apply_coinchee_bid(state, choice)
        # A two-stage private deal still has cards to distribute, but
        # the third pass already fixes the contract and multiplier.
        if state[:taker] && state[:passes] == 3
          add_history(history, event, repository, :contract, round_information_text(state))
        end
        return true
      end

      if choice == :pass
        add_history(history, event, repository, :bid, _('%{player} passes.') % {player: participant_name(actor)})
        state[:passes] += 1
        if state[:passes] == 8
          state[:phase], state[:current_player] = :round_complete, nil
        else
          state[:current_player] = next_player(state, actor)
        end
      else
        state[:taker], state[:trump] = state[:current_player], choice
        add_history(history, event, repository, :contract, round_information_text(state))
        complete_belote_deal(state)
      end
      true
    end

    def preferred_bid(state, actor)
      hand = hand_for(state, actor).filter_map { |card| BeloteCards::DECODED[card] }
      if coinchee?(state)
        if state[:contract]
          defending = unit_for(state, actor) != unit_for(state, state[:taker])
          return 'double' if defending && state[:multiplier] == 1 && BeloteBot.certain_defeat?(hand, state[:trump], state[:contract])
          return 'redouble' if !defending && state[:multiplier] == 2 && BeloteBot.certain_contract?(hand, state[:trump], state[:contract])
          return 'pass'
        end
        strongest = BeloteRules::SUITS.max_by { |suit| BeloteBot.strength(hand, suit) }
        return "80:#{strongest}"
      end

      BeloteBot.bid(bid_choices(state), hand, BeloteCards.decode(state.fetch(:upcard))).to_s
    end
  end
end
