require_relative "game_content"

# Recycling remains part of the game's existing action and seeded shuffle.
# This helper adds public history only after that action has been accepted.
require_relative "game_room_localization"

module GameRoomCardDeckHistory
  using GameRoomLocalization::Translations
  protected

  # Put the reshuffle before this action's messages without ever inserting
  # into a sealed replay prefix. Reducers that already own an event batch
  # (Rummy, 99) can use record_deck_reshuffle directly on that batch.
  def with_deck_event_history(history, state, event, repository)
    previous = state[:recycle]
    batch = []
    accepted = yield(batch)
    if accepted && state[:recycle].to_i > previous.to_i
      record_deck_reshuffle(batch, previous, state[:recycle], repository.event_id(event))
    end
    history.concat(batch) unless batch.empty?
    accepted
  end

  def record_deck_reshuffle(history, previous_count, current_count, event_id)
    return unless current_count.to_i > previous_count.to_i
    key = "reshuffle:#{event_id}"
    return if history.any? { |entry| entry.key == key }

    entry = GameRoomGames::HistoryEntry.new(key: key,
      text: GameRoomContent.utf8(_("The deck was reshuffled.")),
      event_id: event_id, actor: "", kind: :reshuffle)
    # Announce replenishing the deck before the resulting draw/exchange.
    index = history.index { |item| item.event_id == event_id } || history.length
    history.insert(index, entry)
  end
end
