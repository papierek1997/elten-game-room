# encoding: UTF-8
# Rule differences stay on the production table reducer, not a second model.
module GameRoomGames
  module QuotaVariants
    using GameRoomLocalization::Translations
    SUITS = ThreeFiveEight::SUITS

    def option_definitions
      shared = super
      shared.find { |item| item.key == 'card_exchange' }.visible_if = ->(values) { values['variant'] != 'mizerka' }
      [OptionDefinition.new(key: 'variant', label: _('Game variant'), kind: :choice, default: 'classic', choices: [
        OptionChoice.new(value: 'classic', label: _('3-5-8')),
        OptionChoice.new(value: 'mizerka', label: _('Mizerka (7-5-1)')),
        OptionChoice.new(value: 'four', label: _('Four-player Sergeant Major (5-4-2-2)'))
      ])] + shared + [
        OptionDefinition.new(key: 'four_deals_per_player', label: _('Four-player deals per player (0 for no limit)'), kind: :integer, default: 3, visible_if: {'variant'=>'four'}),
        OptionDefinition.new(key: 'four_score_limit', label: _('Four-player score limit (0 for no limit)'), kind: :integer, default: 0, visible_if: {'variant'=>'four'})]
    end

    def normalize_options(options)
      values = super
      # Classic tables predate the selector. Their options are part of saved
      # replay and tournament identities; do not materialize unused defaults.
      if values['variant'] == 'classic'
        values.delete('variant')
        values.delete('four_deals_per_player') if values['four_deals_per_player'] == 3
        values.delete('four_score_limit') if values['four_score_limit'] == 0
      end
      values
    end

    def maximum_players_for_options(options)
      normalize_options(options)['variant'] == 'four' ? 4 : 3
    end
    alias minimum_players_for_options maximum_players_for_options

    def options_error(options, player_count: nil)
      values = normalize_options(options)
      count = values['variant'] == 'four' ? 4 : 3
      return _('This variant requires %{count} players.') % {count: count} if player_count && player_count != count
      if values['variant'] == 'four'
        limits = values.values_at('four_deals_per_player', 'four_score_limit')
        return _('Enter non-negative limits.') unless limits.all? { |n| n.is_a?(Integer) && n >= 0 }
        return _('Set a deal limit or a score limit.') if limits.all?(&:zero?)
      end
      super
    end

    def notification_option_keys(options)
      case normalize_options(options)['variant']
      when 'mizerka' then %w[variant]
      when 'four' then %w[variant card_exchange four_deals_per_player four_score_limit]
      else super
      end
    end
    def notification_variant(options)
      return super if normalize_options(options).fetch('variant', 'classic') == 'classic'
      options_summary(options)
    end

    def options_summary(options)
      values = normalize_options(options)
      case values['variant']
      when 'mizerka' then _('Mizerka (7-5-1); 18 deals; exchange with the talon')
      when 'four'
        [_('Four-player Sergeant Major (5-4-2-2)'),
          _('Deals per player: %{deals}; score limit: %{points}; 0 means no limit') % {deals: values['four_deals_per_player'], points: values['four_score_limit']},
          values['card_exchange'] ? _('card exchange enabled') : _('card exchange disabled')].join('; ')
      else super
      end
    end

    def bot_endgame_card(replay, actor, information, fallback)
      return fallback unless replay.state[:options].fetch('variant', 'classic') == 'classic'
      super
    end

    def bot_action_score(replay, actor, action, context: nil)
      if replay.state[:phase] == :quota_discard
        return 0.0 if action['action'] == 'quota_draw'
        card = action['card']
        rank = card_strength(card)
        # Stop rather than sacrifice useful winners; misere sheds dangerous high cards.
        return replay.state[:contract] == 'MISERE' ? rank - 5.5 : 4.5 - rank
      end
      super
    end

    def legal_actions(replay, actor, context: nil)
      state = replay.state
      talon_selection = state[:options]['variant'] == 'mizerka' &&
        [:quota_discard, :discarding].include?(state[:phase])
      unless talon_selection
        actions = super
        return state[:options]['variant'] == 'four' ? actions.reject { |item| item['action'] == 'stop_exchange' } : actions
      end
      return [] unless same_user?(state[:current_player], actor)
      return [] if state[:private_cards] && !state[:private_reducing] && !same_user?(state[:private_viewer], actor)
      cards = state[:quota_discard_count] < state[:quota_stock_count] ? hand_for(state, actor) : []
      cards.map { |card| {'kind'=>'card', 'action'=>'discard', 'card'=>card, 'card_id'=>card} } +
        [{'kind'=>'command', 'action'=>'quota_draw'}]
    end

    def action_for(selection, replay, actor, context: nil)
      return [:invalid_exchange, nil] if replay.state[:options]['variant'] == 'four' && selection['action'] == 'stop_exchange'
      return super unless replay.state[:phase] == :quota_discard
      return [:not_your_turn, nil] unless same_user?(replay.current_player, actor)
      embedded = selection['card'] if selection['card'].respond_to?(:key?)
      action = (embedded && embedded['action'] || selection['action']).to_s
      card = selected_card(selection)
      valid = legal_actions(replay, actor).any? { |item| item['action'] == action && (action == 'quota_draw' || item['card'] == card) }
      return [:invalid, nil] unless valid
      plan = event_plan(action, action == 'discard' ? card : '')
      [:ok, plan]
    end

    def surface_spec(replay, viewer)
      return super unless replay.state[:phase] == :quota_discard
      # Use the same card surface and discard action as the ordinary kitty.
      view = replay.dup
      view.state = replay.state.merge(phase: :discarding)
      super(view, viewer)
    end

    private

    def apply_deal(state, event, actor, repository, history)
      count = state[:options]['variant'] == 'four' ? 4 : 3
      return false unless state[:players].size == count
      result = super
      if result && state[:options]['variant'] == 'four'
        state[:chooser] = state[:players][state[:dealer_index]]
        state[:current_player] = state[:chooser]
        state[:hands] = state[:complete_hands].transform_values(&:dup)
        state[:complete_hands] = {}
        state[:quota_offers] = []
        state[:quota_return_queue] = []
        if state[:round] > 1 && state[:options]['card_exchange']
          quota_prepare_four_exchange(state)
        end
        message = if state[:phase] == :exchanging
          _('Deal %{round}. Exchange cards before %{dealer} chooses trumps.')
        else
          _('Deal %{round}. %{dealer} chooses trumps.')
        end
        history.last.text = message % {round: state[:round], dealer: participant_name(state[:chooser])}
      end
      result
    end

    def apply_choose_contract(state, event, actor, repository, history)
      if state[:options]['variant'] == 'four'
        return false unless state[:phase] == :choosing_contract && same_user?(actor, state[:chooser]) &&
          available_contracts(state, actor).include?(event['value'].to_s)
        state[:complete_hands] = state[:hands].transform_values(&:dup)
      end
      super
    end

    def available_contracts(state, actor)
      state[:options]['variant'] == 'four' ? SUITS : super
    end

    def ordinary_targets(state)
      dealer = state[:dealer_index]
      case state[:options]['variant']
      when 'mizerka'
        {state[:players][dealer]=>1, state[:players][(dealer+1)%3]=>7, state[:players][(dealer+2)%3]=>5}
      when 'four'
        [5,4,2,2].each_with_index.to_h { |target, offset| [state[:players][(dealer+offset)%4], target] }
      else super
      end
    end

    def misere_targets(state)
      return super unless state[:options]['variant'] == 'mizerka'
      ordinary_targets(state).transform_values { |value| value == 5 ? 5 : 8 - value }
    end

    def prepare_exchange(state, event_id, history)
      return begin_kitty(state, event_id, history) unless state[:options].fetch('variant', 'classic') == 'classic'
      super
    end

    def begin_kitty(state, event_id, history)
      case state[:options]['variant']
      when 'mizerka'
        state[:quota_talon_queue] = [1,2,0].map { |offset| state[:players][(state[:dealer_index]+offset)%3] }
        state[:quota_stock_count] = 13
        state[:quota_previous_exchange] = nil
        quota_next_talon_player(state)
        quota_exchange_notice(state, event_id, history, quota_remaining_text(state))
      when 'four'
        state[:phase] = :playing
        state[:current_player] = state[:players][(state[:dealer_index]+1)%4]
      else super
      end
    end

    def quota_next_talon_player(state)
      actor = state[:quota_talon_queue].shift
      if actor && state[:quota_stock_count] > 0
        state[:phase], state[:current_player] = :quota_discard, actor
        state[:quota_discard_count] = 0
      else
        state[:phase], state[:current_player] = :playing, state[:chooser]
      end
    end

    def apply_replay_event(state, event, session, repository, history)
      if state[:phase] == :quota_discard
        actor = repository.actor_of(event, session)
        return false unless same_user?(actor, state[:current_player])
        case event['action']
        when 'discard'
          hand = hand_for(state, actor)
          return false unless state[:quota_discard_count] < state[:quota_stock_count] && hand.include?(event['value'])
          hand.delete_at(hand.index(event['value']))
          state[:discards] << event['value']
          state[:quota_discard_count] += 1
          history << HistoryEntry.new(key: "discard:#{repository.event_id(event)}", event_id: repository.event_id(event),
            actor: actor, kind: :discard, text: _('%{player} set aside a card.') % {player: participant_name(actor)})
          quota_exchange_notice(state, repository.event_id(event), history, quota_remaining_text(state))
          return true
        when 'quota_draw'
          return false unless event['value'].to_s.empty?
          count = state[:quota_discard_count]
          if state[:private_cards] && count > 0
            private_request_draw(state, actor: actor, count: count, purpose: 'mizerka', public: false)
          else
            hand_for(state, actor).concat(state[:kitty].shift(count))
            state[:quota_stock_count] -= count
            quota_complete_exchange(state, actor, count, repository.event_id(event), history)
            quota_next_talon_player(state)
            quota_exchange_notice(state, repository.event_id(event), history, quota_remaining_text(state)) if state[:phase] == :quota_discard
          end
          return true
        else return false
        end
      end
      super
    end

    def hand_header(state, viewer)
      if state[:options]['variant'] == 'mizerka' && [:discarding, :quota_discard].include?(state[:phase])
        return _('Your hand') unless same_user?(state[:current_player], viewer)
        previous = state[:quota_previous_exchange]
        return _('Your hand; choose cards to set aside, then draw replacements') + '. ' +
          [(quota_exchanged_text(*previous) if previous), quota_remaining_text(state)].compact.join(' ')
      end
      return _('Your hand') if state[:options]['variant'] == 'four' && state[:phase] == :choosing_contract
      super
    end

    def quota_exchanged_text(actor, count)
      n_('%{player} exchanged %{count} card.', '%{player} exchanged %{count} cards.', count) %
        {player: participant_name(actor), count: count}
    end

    def quota_remaining_text(state)
      count = state[:quota_stock_count] - state[:quota_discard_count]
      n_('%{player} can still set aside %{count} card.', '%{player} can still set aside %{count} cards.', count) %
        {player: participant_name(state[:current_player]), count: count}
    end

    def quota_exchange_notice(state, event_id, history, text)
      history << HistoryEntry.new(key: "quota:#{event_id}:#{history.size}", event_id: event_id,
        actor: state[:current_player], kind: :notice, text: text)
    end

    def quota_complete_exchange(state, actor, count, event_id, history)
      state[:quota_previous_exchange] = [actor, count]
      quota_exchange_notice(state, event_id, history, quota_exchanged_text(actor, count))
    end

    def command_surface(state, replay, viewer)
      return nil unless same_user?(state[:current_player], viewer)
      if state[:options]['variant'] == 'mizerka' && [:discarding, :quota_discard].include?(state[:phase])
        return GameSurfaces::CommandPanelSpec.new(commands: [GameSurfaces::Command.new(id: 'quota_draw',
          label: _('Draw replacement cards'), enabled: true, payload: {})])
      end
      if state[:options]['variant'] == 'four' && state[:phase] == :exchanging
        return nil # All owed exchanges are mandatory in this variant.
      end
      super
    end

    def round_text(state)
      return super if state[:options].fetch('variant', 'classic') == 'classic'
      details = state[:players].map { |p| _('%{player}: %{tricks}/%{target}') % {player: participant_name(p), tricks: state[:tricks][p], target: state[:targets][p]} }
      _('Deal %{round}. %{details}.') % {round: state[:round], details: details.join('; ')}
    end

    def quota_match_finished?(state)
      return state[:round] >= 18 unless state[:options]['variant'] == 'four'
      deals = state[:options]['four_deals_per_player'].to_i * 4
      points = state[:options]['four_score_limit'].to_i
      (deals > 0 && state[:round] >= deals) || (points > 0 && state[:scores].values.max >= points)
    end

    # Allocate integer obligations before cards are selected. With four seats
    # there are at most four debtor/creditor edges. Maximise distinct pairs,
    # then avoid exchanges to the giver's left, as in the published variant.
    def quota_prepare_four_exchange(state)
      gains = state[:previous_deltas].select { |_p,n| n > 0 }
      debts = state[:previous_deltas].select { |_p,n| n < 0 }.transform_values { |n| -n }
      return if gains.empty?
      edges = gains.keys.product(debts.keys)
      best, best_score = nil, nil
      visit = lambda do |index, supply, demand, allocations|
        if index == edges.size
          return unless supply.values.all?(&:zero?) && demand.values.all?(&:zero?)
          used = allocations.select { |_edge,n| n > 0 }
          left = used.sum { |(giver,target),n| next_player(state[:players], giver) == target ? n : 0 }
          score = [used.size, -left]
          if best_score.nil? || (score <=> best_score) > 0
            best, best_score = used.dup, score
          end
          return
        end
        giver, target = edges[index]
        0.upto([supply[giver], demand[target]].min) do |n|
          visit.call(index+1, supply.merge(giver=>supply[giver]-n), demand.merge(target=>demand[target]-n), allocations.merge([giver,target]=>n))
        end
      end
      visit.call(0, gains, debts, {})
      state[:quota_obligations] = best || {}
      state[:phase] = :exchanging
      state[:current_player] = gains.keys.first
    end

    def eligible_exchange_targets(state, actor)
      return super unless state[:options]['variant'] == 'four'
      state[:quota_obligations].filter_map { |(giver,target),n| target if giver == actor && n > 0 }
    end

    def apply_stop_exchange(state, event, actor, repository, history)
      return false if state[:options]['variant'] == 'four'
      super
    end

    def apply_exchange(state, event, actor, repository, history)
      return super unless state[:options]['variant'] == 'four'
      return false unless state[:phase] == :exchanging && same_user?(state[:current_player], actor)
      target, card = event['value'].to_s.split('|',2)
      giver, target = player_key(state, actor), player_key(state, target)
      return false unless eligible_exchange_targets(state, giver).include?(target) && hand_for(state, giver).include?(card)
      state[:hands][giver].delete_at(state[:hands][giver].index(card))
      state[:hands][target] << card
      state[:quota_obligations][[giver,target]] -= 1
      state[:quota_offers] << {giver: giver, target: target, card: card}
      history << HistoryEntry.new(key: "offer:#{repository.event_id(event)}", event_id: repository.event_id(event), actor: actor,
        kind: :exchange, text: _('%{giver} offered a card to %{target}.') % {giver: participant_name(giver), target: participant_name(target)})
      next_giver = state[:players].find { |p| !eligible_exchange_targets(state, p).empty? }
      if next_giver
        state[:current_player] = next_giver
      else
        # Competing offers of one suit are resolved highest offer first, so
        # the better offer receives the debtor's highest card of that suit.
        state[:quota_return_queue] = state[:quota_offers].sort_by { |offer| [state[:players].index(offer[:target]), SUITS.index(card_suit(offer[:card])), -card_strength(offer[:card])] }
        quota_next_four_return(state)
      end
      true
    end

    def quota_next_four_return(state)
      offer = state[:quota_return_queue].shift
      state[:pending_exchange] = offer
      state[:phase] = offer ? :exchange_return : :choosing_contract
      state[:current_player] = offer ? offer[:target] : state[:chooser]
    end

    def exchange_return_cards(state, actor)
      return super unless state[:options]['variant'] == 'four'
      offer = state[:pending_exchange]
      return [] unless offer && same_user?(offer[:target], actor)
      [highest_card_of_suit(hand_for(state, actor), card_suit(offer[:card]))].compact
    end

    def apply_exchange_return(state, event, actor, repository, history)
      return super unless state[:options]['variant'] == 'four'
      offer = state[:pending_exchange]
      return false unless state[:phase] == :exchange_return && offer && same_user?(offer[:target], actor)
      card = event['value']
      return false unless hand_for(state, actor).include?(card)
      return false unless state[:private_reducing] || exchange_return_cards(state, actor).include?(card)
      state[:hands][offer[:target]].delete_at(state[:hands][offer[:target]].index(card))
      state[:hands][offer[:giver]] << card
      history << HistoryEntry.new(key: "exchange:#{repository.event_id(event)}", event_id: repository.event_id(event), actor: actor,
        kind: :exchange, text: _('%{giver} completed an exchange with %{target}.') % {giver: participant_name(offer[:giver]), target: participant_name(actor)})
      quota_next_four_return(state)
      true
    end
  end
end
