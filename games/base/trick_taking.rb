require_relative '../../lib/game_room_localization'

module GameRoomGames
  # Read from the public record without adding to saved games or touching a hand.
  module TrickTaking
    using GameRoomLocalization::Translations
    attr_writer :trick_speech_preferences

    def compact_trick_speech?
      @trick_speech_preferences && @trick_speech_preferences.call['compact_trick_speech'] == true
    end

    def personal_settings_label; _('Toggle short card announcements'); end
    def personal_settings_action; :toggle_compact_trick_speech; end

    def shortcut_features
      super + [:last_trick]
    end

    def shortcut_feature_data(feature, replay, viewer)
      return nil unless replay&.state
      return {message: completed_trick_text(replay)} if feature == :last_trick
      if feature == :table_cards && compact_trick_speech?
        plays = replay.state[:current_trick] || replay.state[:trick]
        return {message: trick_card_names(plays)} if plays.is_a?(Array) && !plays.empty?
      end
      super
    end

    def describe_event_for_display(event, repository, replay, viewer, surface_state: {})
      messages = super
      return messages unless compact_trick_speech? && messages && !messages.empty?

      entries = GameRoomSnapshot.history_for_event(replay.history, repository.event_id(event).to_i)
      replacements = {}
      entries.each do |entry|
        if entry.kind == :play
          card = entry.value || (card_from_trick_event(event, announcement: true) if respond_to?(:card_from_trick_event, true))
          replacements[entry.text] = trick_card_name(card) if card
        elsif entry.kind == :reveal && respond_to?(:trick_from_public_reveals, true)
          cards, = trick_from_public_reveals(replay, entry)
          replacements[entry.text] = cards.map { |card| trick_card_name(card) }.join(', ')
        end
      end
      replacements.empty? ? messages : Array(messages).map { |text| replacements.fetch(text, text) }
    end

    private

    def trick_card_name(card)
      respond_to?(:card_label, true) ? card_label(card) : playing_card_label(card)
    end

    def trick_card_values(plays)
      plays.map { |play| play.is_a?(Hash) ? play.fetch(:card) : play.last }
    end

    def trick_card_names(plays)
      trick_card_values(plays).map { |card| trick_card_name(card) }.join(', ')
    end

    def trick_event_id(event)
      (event['__id'] || event['id']).to_i
    end

    def completed_trick_data(replay)
      return trick_from_public_reveals(replay) if respond_to?(:trick_from_public_reveals, true)
      state = replay.state
      return if state.key?(:play_count) && state[:play_count] < state.fetch(:seats).size
      winner, cards = nil, []
      replay.history.reverse_each do |entry|
        break if [:deal, :start].include?(entry.kind)
        if entry.kind == :trick
          break if winner
          winner = entry.actor
        elsif winner && entry.kind == :play
          card = entry.value
          if !card && respond_to?(:card_from_trick_event, true)
            event = replay.accepted_events.reverse_each.find { |row| trick_event_id(row) == entry.event_id.to_i }
            card = card_from_trick_event(event) if event
          end
          cards << card if card
        end
      end
      [cards.reverse, winner] unless cards.empty?
    end

    def completed_trick_text(replay)
      cards, winner = completed_trick_data(replay)
      return _('No trick has been completed in this deal.') unless cards && !cards.empty?

      names = cards.map { |card| trick_card_name(card) }.join(', ')
      return "#{names}. #{_('No one takes the cards.')}" unless winner
      _('%{cards}. Trick taken by %{player}.') % {cards: names, player: participant_name(winner)}
    end
  end
end
