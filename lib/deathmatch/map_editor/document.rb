require_relative '../map_format'
require_relative '../maps'
require_relative '../presents'
require_relative 'entities'

module GameRoomDeathmatch
  module MapEditor
    class Error < ArgumentError
      attr_reader :code
      def initialize(code)
        @code = code
        super(code.to_s)
      end
    end

    class Document
      include Entities
      MAX_BYTES = 32 * 1024 * 1024
      ENTITY_LIMIT = 10_000
      UNDO_LIMIT = 50
      UNDO_CELLS = 2_004_002
      TILES = (['-1'] + (0..36).map(&:to_s)).map(&:freeze).freeze
      attr_reader :width, :height, :revision, :load_warnings

      def self.parse(raw, source_file: 'editor.dat')
        raise Error.new(:file_too_large) if raw.bytesize > MAX_BYTES
        data = RTRMapImporter.parse(raw, source_file: source_file)
        raise Error.new(:invalid_map) unless RTRMapImporter.rebuild(data) == raw.b
        document = allocate
        document.send(:load_data, data)
        document.mark_saved
        document
      end

      def initialize(name:, width:, height:, loot: 0)
        dimensions!(width, height)
        name = valid_name(name)
        loot = valid_loot(loot)
        load_data({header: [name, (width - 1).to_s, (height - 1).to_s, loot.to_s],
          width: width, height: height, tile_runs: [['-1', width * height]], entity_lines: [],
          newline: "\r\n", final_newline: true, bom: false})
      end

      def name; @header[0]; end
      def loot; @header[3].to_i; end
      def dirty?; @saved_revision != @revision; end
      def undo_count; @undo.length; end
      def mark_saved; @saved_revision = @revision; end
      def mark_unsaved; @saved_revision = nil; end

      def serialize
        text = (@header + @tiles + @tail).join(@newline)
        text << @newline if @final_newline
        (@bom ? "\xEF\xBB\xBF".b : ''.b) + text.b
      end

      def tile_at(x, y)
        coordinates!(x, y)
        @tiles[x * @height + y]
      end

      def paint(x, y, token)
        coordinates!(x, y)
        fill_indices([x * @height + y], token)
      end

      def fill_row(y, token)
        coordinates!(0, y)
        fill_indices((0...@width).map { |x| x * @height + y }, token)
      end

      def fill_column(x, token)
        coordinates!(x, 0)
        fill_indices(x * @height...(x + 1) * @height, token)
      end

      def fill_rectangle(first, last, token)
        raise Error.new(:markers_missing) unless first && last
        coordinates!(*first)
        coordinates!(*last)
        left, right = [first[0], last[0]].minmax
        top, bottom = [first[1], last[1]].minmax
        indices = (left..right).flat_map { |x| (top..bottom).map { |y| x * @height + y } }
        fill_indices(indices, token)
      end

      def fill_unused(token)
        fill_indices((0...@tiles.length).select { |index| @tiles[index] == '-1' }, token)
      end

      def rename(name)
        replace_header(0, valid_name(name))
      end

      def set_loot(value)
        replace_header(3, valid_loot(value).to_s)
      end

      def resize_loss(width, height)
        dimensions!(width, height)
        {cells: @width * @height - [width, @width].min * [height, @height].min,
          entities: @entities.count { |entry| entry[:x] >= width || entry[:y] >= height }}
      end

      def resize(width, height, allow_loss: false)
        loss = resize_loss(width, height)
        raise Error.new(:resize_loss) if !allow_loss && loss.values.any?(&:positive?)
        return false if width == @width && height == @height
        remember(:resize, [@width, @height, @header.dup, @tiles, @tail.dup], @tiles.length + @tail.length)
        tiles = Array.new(width * height, '-1'.freeze)
        [@width, width].min.times do |x|
          [@height, height].min.times { |y| tiles[x * height + y] = @tiles[x * @height + y] }
        end
        erase_entities(@entities.select { |entry| entry[:x] >= width || entry[:y] >= height })
        @width, @height, @tiles = width, height, tiles
        @header[1], @header[2] = (width - 1).to_s.freeze, (height - 1).to_s.freeze
        reindex_entities
        true
      end

      def undo
        entry = @undo.pop
        return false unless entry
        kind, value, @revision, cost = entry
        @undo_cost -= cost
        case kind
        when :tiles then value.each { |index, token| @tiles[index] = token }
        when :header then @header[value[0]] = value[1]
        when :tail then @tail = value; reindex_entities
        when :append then @tail.slice!(value, 4); reindex_entities
        when :resize
          @width, @height, @header, @tiles, @tail = value
          reindex_entities
        end
        true
      end

      def info
        map = Maps::Map.new(RTRMapImporter.parse(serialize, source_file: 'editor.dat'))
        stats = map.floor_statistics
        eight = stats[:spawn_cells] >= 8 && map.spawns.length == 8 && map.spawns.all? do |x, y|
          map.walkable?(x, y, 0.22)
        end && map.spawns.combination(2).all? { |a, b| Math.hypot(a[0] - b[0], a[1] - b[1]) >= 0.6 }
        area = stats[:largest]
        maximum = [[area / 300, 2].max, 8].min
        minimum = [area <= 12_000 ? 2 : area <= 30_000 ? 3 : area <= 60_000 ? 4 : 6, maximum].min
        {width: @width, height: @height, walkable: stats[:walkable], largest: area,
          recommended_min: minimum, recommended_max: maximum, eight_players: eight,
          warnings: map.warnings.length, entities: @entities.length}
      end

      private

      def load_data(data)
        @header = data.fetch(:header).map { |line| line.dup.freeze }
        @width, @height = data.values_at(:width, :height)
        @tiles = data.fetch(:tile_runs).flat_map { |token, count| [token.dup.freeze] * count }
        @tail = data.fetch(:entity_lines).map { |line| line.dup.freeze }
        @newline, @final_newline, @bom = data.values_at(:newline, :final_newline, :bom)
        @load_warnings = Array(data[:warnings]).length
        @undo, @revision, @serial, @undo_cost = [], 0, 0, 0
        reindex_entities
        raise Error.new(:entity_limit) if @entities.length > ENTITY_LIMIT
      end

      def coordinates!(x, y)
        raise Error.new(:coordinates) unless x.is_a?(Integer) && y.is_a?(Integer) &&
          x.between?(0, @width - 1) && y.between?(0, @height - 1)
      end

      def dimensions!(width, height)
        raise Error.new(:dimensions) unless [width, height].all? { |n| n.is_a?(Integer) && n.between?(1, 1001) }
      end

      def valid_name(value)
        name = value.to_s.dup.force_encoding(Encoding::UTF_8)
        raise Error.new(:name) unless name.valid_encoding? && !name.strip.empty? && !name.match?(/[\r\n\x00-\x1f]/)
        name.freeze
      end

      def valid_loot(value)
        raise Error.new(:loot) unless value.is_a?(Integer) && value.between?(0, Presents::MAX_SLOTS)
        value
      end

      def remember(kind, value, cost = 1)
        @undo << [kind, value, @revision, cost]
        @undo_cost += cost
        while @undo.length > 1 && (@undo.length > UNDO_LIMIT || @undo_cost > UNDO_CELLS)
          @undo_cost -= @undo.shift[3]
        end
        @serial += 1
        @revision = @serial
      end

      def fill_indices(indices, token)
        token = TILES.find { |value| value == token.to_s }
        raise Error.new(:tile) unless token
        changes = indices.filter_map { |i| [i, @tiles[i]] if @tiles[i] != token }
        return 0 if changes.empty?
        remember(:tiles, changes, changes.length)
        changes.each { |i, _previous| @tiles[i] = token }
        changes.length
      end

      def replace_header(index, value)
        return false if @header[index] == value
        remember(:header, [index, @header[index]])
        @header[index] = value.freeze
        true
      end
    end
  end
end
