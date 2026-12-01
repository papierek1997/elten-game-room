require_relative '../game_room_localization'

module GameSurfaces
  # A list position belongs to one rendering. A card and its destination or
  # mode have separate stable IDs; labels can be translated or identical.
  module CardChoiceCursor
    using GameRoomLocalization::Translations
    private

    def choice_id(choice)
      return choice.id.to_s if choice.respond_to?(:id)
      return (choice['id'] || choice[:id]).to_s if choice.respond_to?(:key?)
      ''
    end

    def choice_snapshot(pending, index)
      card = pending.fetch(:card)
      selected = card_choices(card)[index] if index >= 0
      {'card_id'=>card_id(card), 'card_index'=>pending.fetch(:card_index), 'choice_id'=>choice_id(selected)}
    end

    def resolve_choice(saved, cards)
      return unless saved.is_a?(Hash)
      id = (saved['choice_id'] || saved[:choice_id]).to_s
      card_id_value = (saved['card_id'] || saved[:card_id]).to_s
      return if id.empty? || card_id_value.empty?
      index = cards.index { |card| card_id(card) == card_id_value }
      return unless index
      card = cards[index]
      target = card_choices(card).index { |choice| choice_id(choice) == id }
      {card:card, card_index:index, choice_index:target} if target
    end

    def restore_choice_cursor(zone, state, saved, cards, index, available:)
      pending = resolve_choice(saved, cards) if available
      @closed_choices ||= {}
      @closed_choices.delete(zone)
      card = cards[index] if index && index >= 0
      return [pending, nil] if pending || !card
      id = card_id(card)
      if saved
        # If the picker became a direct action, its old confirmation is
        # not consent to play the card (a late intercept even has a cost).
        @closed_choices[zone] = id if card_choices(card).empty?
        return [nil, _('The game changed before your action was accepted. Please choose again.')]
      end
      @closed_choices[zone] = id if state.fetch('closed_card_choices', {})[zone] == id
      [nil, nil]
    end

    def guard_choice_confirmation(zone, card)
      id = @closed_choices&.delete(zone)
      return false unless card && id && card_id(card) == id
      speak(card_label(card))
      true
    end
  end

  # Local presentation only. Raw hand order identifies the last received card;
  # displayed order identifies the predecessor after playing a card/packet.
  module CardHandCursor
    def self.snapshot(cards, raw_order, epoch, index)
      ids = cards.map { |card| card.id.to_s }
      { "ids" => ids, "raw_ids" => raw_order.to_a.map(&:to_s),
        "epoch" => epoch.to_s, "selected_id" => ids[index.to_i] }
    end

    def self.resolve(cards, raw_order, epoch, previous, index, sorted: false, select_drawn: true)
      previous = {} unless previous.is_a?(Hash)
      ids = cards.map { |card| card.id.to_s }
      raw = raw_order.to_a.map(&:to_s)
      old = previous["ids"].to_a
      same_hand = previous.key?("ids") && previous["epoch"] == epoch.to_s
      unless same_hand
        index = previous.key?("ids") ? 0 : [[index.to_i, 0].max, [cards.length - 1, 0].max].min
        return [cards, index, false]
      end

      added = raw - previous["raw_ids"].to_a
      unless sorted
        order = (old & ids) + added + (ids - old - added)
        by_id = cards.to_h { |card| [card.id.to_s, card] }
        cards = order.filter_map { |id| by_id[id] }
        ids = cards.map { |card| card.id.to_s }
      end
      selected = previous["selected_id"]
      target = added.reverse.find { |id| ids.include?(id) } if select_drawn
      target ||= selected if ids.include?(selected)
      if target == nil
        position = old.index(selected) || index.to_i
        target = old.take(position).reverse.find { |id| ids.include?(id) }
        target ||= old.drop(position + 1).find { |id| ids.include?(id) }
        target ||= ids.first
      end
      [cards, ids.index(target) || 0, target != nil && target != selected]
    end

    def self.navigation_index(card_ids, current_index, playable_ids, direction)
      allowed = playable_ids.to_a.each_with_object({}) { |id, result| result[id.to_s] = true }
      candidates = card_ids.to_a.each_index.select { |index| allowed[card_ids[index].to_s] }
      return nil if candidates.empty?

      current = current_index.to_i
      if direction.to_i < 0
        candidates.reverse.find { |index| index < current } || candidates.last
      else
        candidates.find { |index| index > current } || candidates.first
      end
    end

    # Pure decision shared by ordinary hands and packet hands. Their UI-specific
    # guards (open choice/prepared packet) remain with the owning surface.
    def self.playable_navigation(card_ids, current_index, payload)
      playable = payload['card_ids'] || payload[:card_ids]
      target = navigation_index(card_ids, current_index, playable, payload['direction'] || payload[:direction])
      return [nil, nil] if target == nil
      auto_id = (payload['auto_card_id'] || payload[:auto_card_id]).to_s
      action = payload['auto_action'] || payload[:auto_action]
      automatic = playable.to_a.map(&:to_s).uniq.length == 1 &&
        card_ids[target].to_s == auto_id && action.respond_to?(:to_h)
      [target, automatic ? action : nil]
    end
  end
end
