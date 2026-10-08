require_relative '../audio'

module GameRoomDeathmatch
  module MapEditor
    module Entities
      def entities_at(x, y)
        @entity_index.fetch([x, y], []).dup.freeze
      end

      def add_ambient(x, y, label)
        coordinates!(x, y)
        raise Error.new(:ambient) unless Audio::AMBIENT_IDS.include?(label)
        append_entity(['4', label, x.to_s, y.to_s], category: 4, label: label, x: x, y: y)
      end

      def toggle_door(x, y)
        coordinates!(x, y)
        doors = entities_at(x, y).select { |entry| entry[:category] == 6 }
        return remove_selected(doors) unless doors.empty?
        append_entity(['6', y.to_s, x.to_s, 'hdoor'], category: 6, label: 'hdoor', x: x, y: y)
      end

      def remove_entities(x, y)
        coordinates!(x, y)
        remove_selected(entities_at(x, y))
      end

      private

      def append_entity(raw, category:, label:, x:, y:)
        raise Error.new(:entity_limit) if @entities.length >= Document::ENTITY_LIMIT
        remember(:append, @append_offset)
        record = raw.map { |line| line.dup.freeze }.freeze
        entry = {category: category, label: label.dup.freeze, x: x, y: y,
          offset: @append_offset, raw: record}.freeze
        @tail.insert(@append_offset, *record)
        @append_offset += 4
        @entities << entry
        (@entity_index[[x, y]] ||= []) << entry
        1
      end

      def remove_selected(entries)
        return 0 if entries.empty?
        remember(:tail, @tail.dup, @tail.length)
        erase_entities(entries)
        reindex_entities
        entries.length
      end

      def erase_entities(entries)
        entries.sort_by { |entry| -entry[:offset] }.each { |entry| @tail.slice!(entry[:offset], 4) }
      end

      def reindex_entities
        data = {width: @width, height: @height, entity_lines: @tail, warnings: []}
        RTRMapImporter.parse_entities(data)
        @entities = data[:entities].map do |entry|
          {category: entry[:category], label: entry[:label].freeze, x: entry[:x], y: entry[:y],
            offset: entry[:line] - 5 - @width * @height, raw: entry[:raw].freeze}.freeze
        end
        @entity_index = @entities.group_by { |entry| [entry[:x], entry[:y]] }
        @append_offset = @entities.empty? ? 0 : @entities.last[:offset] + 4
      end
    end
  end
end
