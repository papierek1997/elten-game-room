# frozen_string_literal: true
require_relative 'game_history_navigation'

module GameRoomHistory
  # One detached presentation snapshot. Even a mutable game-supplied log may
  # change an old text or timestamp without changing its size or event IDs.
  # Verify the scalar values actually used on screen, retaining unchanged rows.
  class TableProjection
    Row = Data.define(:key, :entry)
    EMPTY = [].freeze
    attr_reader :entries
    protected attr_reader :game_rows, :activity_rows, :last_key

    def initialize(game_entries, times, activities, native_order, previous:)
      old_games = previous ? previous.game_rows : EMPTY
      old_activities = previous ? previous.activity_rows : EMPTY
      @game_rows = game_entries.map.with_index do |message, i|
        id = message.event_id.to_i
        row(old_games[i], times.fetch(id, 0), id, 0, i, :game, message.text.to_s)
      end.freeze
      @activity_rows = activities.map.with_index do |(id, sequence, time, category, text), i|
        row(old_activities[i], native_order ? sequence : time, id, 1, i, category, text) unless text.empty?
      end.freeze

      if previous && retains_prefix?(old_games, game_rows) && retains_prefix?(old_activities, activity_rows)
        tail = game_rows.drop(old_games.length).concat(activity_rows.drop(old_activities.length)).compact
        if tail.empty?
          @entries, @last_key = previous.entries, previous.last_key
          return freeze
        end
        tail.sort_by!(&:key) if tail.size > 1
        if !previous.last_key || (previous.last_key <=> tail.first.key) <= 0
          @entries = (previous.entries + tail.map(&:entry)).freeze
          @last_key = tail.last.key
          return freeze
        end
      end
      ordered = (game_rows + activity_rows).compact.sort_by!(&:key)
      @entries, @last_key = ordered.map(&:entry).freeze, ordered.last&.key
      freeze
    end

    # Export and navigation callers historically receive editable entries.
    # The ordinary form reads the immutable projection without cloning it.
    def editable_entries
      entries.map { |entry| Entry.new(text: entry.text.dup, category: entry.category, order_key: entry.order_key) }
    end

    private

    def retains_prefix?(old, current)
      old.length <= current.length && old.each_index.all? { |i| old[i].equal?(current[i]) }
    end

    def row(old, time, id, source, index, category, text)
      # Source and index are fixed by the array and slot used to retrieve old.
      if old && old.key[0] == time && old.key[1] == id && old.entry.category == category && old.entry.text == text
        return old
      end
      key=[time, id, source, index].freeze
      entry = Entry.new(text: text.frozen? ? text : text.dup.freeze, category: category,order_key:key).freeze
      Row.new(key, entry)
    end
  end
end
