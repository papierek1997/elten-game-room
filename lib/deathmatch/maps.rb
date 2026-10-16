require_relative 'maps_data'
require_relative 'clocktower_wider_data'
require_relative 'map_catalog'
require_relative 'raycast'
require_relative 'arena_maps'

module GameRoomDeathmatch
  module Maps
    def self.deep_freeze(value)
      case value
      when Hash
        value.each { |key, item| deep_freeze(key); deep_freeze(item) }
      when Array
        value.each { |item| deep_freeze(item) }
      end
      value.freeze
    end

    def self.all
      @all ||= ([LegacyMap.new] + (MapData::RECORDS + [MapData::CLOCKTOWER_WIDER, ArenaMaps.hill]).map { |data| Map.new(data) }).sort_by { |map| [map.name.downcase, map.id] }.freeze
    end

    deep_freeze(MapCatalog::RECOMMENDATIONS)
    deep_freeze(MapCatalog::CORRECTIONS)
    deep_freeze(MapCatalog::REMOVED)

    def self.selectable
      @selectable ||= all.reject { |map| MapCatalog::REMOVED.include?(map.id) }.freeze
    end

    def self.recommendation(id)
      MapCatalog::RECOMMENDATIONS.fetch(id)
    end

    def self.fetch(id = 'arena')
      @index ||= all.each_with_object({}) { |map, index| index[map.id] = map }.freeze
      @index.fetch(id.nil? ? 'arena' : id)
    end

    def self.rejected
      deep_freeze(MapData::REJECTED)
    end

    class Map
      attr_reader :id, :name, :width, :height, :bounds, :ambient, :entities, :doors, :warnings, :data

      def initialize(data)
        @data = data
        @id, @name, @width, @height = data.values_at(:id, :name, :width, :height)
        # Original integer coordinates remain cell centers, not translated tile corners.
        @bounds = [-0.5, -0.5, @width - 0.5, @height - 0.5]
        @ambient, @entities, @doors, @warnings = data.values_at(:ambient, :entities, :doors, :warnings)
        @corrections = MapCatalog::CORRECTIONS.fetch(@id, {})
        @doors = corrected_doors
        Maps.deep_freeze(@data)
        Maps.deep_freeze(@bounds)
      end

      def walls
        ensure_geometry
        @walls
      end

      def floor_statistics
        ensure_geometry
        component = largest_floor_component
        {walkable: @surfaces.count { |surface| !surface.nil? }, largest: component.length,
          spawn_cells: component.count { |index| @surfaces[index] > 0 }}
      end

      def surface_regions
        ensure_geometry
        @surface_regions
      end

      def loot_regions
        return surface_regions unless @corrections && @corrections[:reachable_loot]
        @loot_regions ||= reachable_loot_regions
      end

      def contains?(x, y, radius = 0.0)
        return false unless [x, y, radius].all? { |v| finite?(v) } && radius >= 0
        left, bottom, right, top = @bounds
        x - radius >= left && x + radius <= right && y - radius >= bottom && y + radius <= top
      end

      def tile_at(x, y)
        ensure_geometry
        index = cell_index(x, y)
        index ? @tiles[index] : nil
      end

      def surface_at(x, y)
        ensure_geometry
        index = cell_index(x, y)
        index ? @surfaces[index] : nil
      end

      def solid_cell?(cx, cy)
        ensure_geometry
        return true unless cx.between?(0, @width - 1) && cy.between?(0, @height - 1)
        @surfaces[cx * @height + cy].nil?
      end

      def walkable?(x, y, radius = 0.35)
        return false unless contains?(x, y, radius)
        ensure_geometry
        low_x, high_x = [(x - radius - 0.5).ceil, 0].max, [(x + radius + 0.5).floor, @width - 1].min
        low_y, high_y = [(y - radius - 0.5).ceil, 0].max, [(y + radius + 0.5).floor, @height - 1].min
        (low_x..high_x).each do |cx|
          (low_y..high_y).each do |cy|
            next if @surfaces[cx * @height + cy]
            dx = [cx - 0.5 - x, 0.0, x - cx - 0.5].max
            dy = [cy - 0.5 - y, 0.0, y - cy - 0.5].max
            return false if dx * dx + dy * dy <= radius * radius
          end
        end
        true
      end

      def spawns
        return @spawns if @spawns
        ensure_geometry
        cells = largest_floor_component.select { |index| @surfaces[index] > 0 }.sort
        raise ArgumentError, "#{@id}: fewer than eight connected spawn cells" if cells.length < 8
        points = cells.map { |index| [index / @height, index % @height] }
        selected, distances = [], Array.new(points.length, Float::INFINITY)
        next_index = 0
        8.times do
          point = points[next_index]
          selected << point
          points.each_with_index do |candidate, index|
            distance = (point[0] - candidate[0]) ** 2 + (point[1] - candidate[1]) ** 2
            distances[index] = distance if distance < distances[index]
          end
          next_index = distances.each_index.max_by { |index| distances[index] }
        end
        @spawns = Maps.deep_freeze(selected)
      end

      def wall_distance(x, y, dx, dy)
        return 0.0 unless contains?(x, y) && finite?(dx) && finite?(dy)
        length = Math.hypot(dx, dy)
        return 0.0 unless length > 0 && length.finite?
        ensure_geometry
        dx, dy = dx / length, dy / length
        left, bottom, right, top = @bounds
        distances = []
        distances << (right - x) / dx if dx > 0
        distances << (left - x) / dx if dx < 0
        distances << (top - y) / dy if dy > 0
        distances << (bottom - y) / dy if dy < 0
        distance = distances.min
        @walls.each do |left, bottom, right, top|
          distance = Raycast.box_distance(x, y, dx, dy, left, bottom, right, top, distance)
        end
        distance
      end

      private

      def corrected_doors
        labels = @corrections.fetch(:door_labels, {})
        doors = @doors.map do |door|
          label = labels[door.values_at(:x, :y)]
          label ? door.merge(label: label) : door
        end
        doors.concat(@corrections.fetch(:added_doors, []).map { |x, y, label| {x: x, y: y, label: label} })
        Maps.deep_freeze(doors)
      end

      def reachable_loot_regions
        ensure_geometry
        reachable = largest_floor_component.to_h { |index| [index, true] }
        regions = surface_regions.flat_map do |region|
          next [] unless region[:surface] > 0
          left, bottom, right, top = region[:bounds]
          (left.ceil...right.ceil).flat_map do |x|
            runs, y = [], bottom.ceil
            while y < top.ceil
              unless reachable[x * @height + y]
                y += 1
                next
              end
              first = y
              y += 1
              y += 1 while y < top.ceil && reachable[x * @height + y]
              runs << {surface: region[:surface], bounds: [x - 0.5, first - 0.5, x + 0.5, y - 0.5]}
            end
            runs
          end
        end
        Maps.deep_freeze(regions)
      end

      def ensure_geometry
        return if @walls
        @tiles = @data[:tile_runs].flat_map { |token, count| [token] * count }
        # Doors remain open in this static projection; invalid tokens stay blocked and unmodified.
        @surfaces = @tiles.map { |token| token == '-1' ? -1 : (token.match?(/\A[0-9]+\z/) && token.to_i.between?(1, 36) ? token.to_i : nil) }
        @doors.each do |door|
          @surfaces[door[:x] * @height + door[:y]] = -1 if door[:x].between?(0, @width - 1) && door[:y].between?(0, @height - 1)
        end
        build_regions
        [@tiles, @surfaces, @walls, @surface_regions].each { |value| Maps.deep_freeze(value) }
      end

      def largest_floor_component
        seen, largest = Array.new(@surfaces.length, false), []
        @surfaces.each_index do |start|
          next if seen[start] || !@surfaces[start]
          queue, cursor = [start], 0
          seen[start] = true
          while cursor < queue.length
            index = queue[cursor]
            cursor += 1
            x, y = index / @height, index % @height
            neighbours = []
            neighbours << index - @height if x > 0
            neighbours << index + @height if x < @width - 1
            neighbours << index - 1 if y > 0
            neighbours << index + 1 if y < @height - 1
            neighbours.each do |other|
              next if seen[other] || !@surfaces[other]
              seen[other] = true
              queue << other
            end
          end
          largest = queue if queue.length > largest.length
        end
        largest
      end

      def build_regions
        regions, previous = [], {}
        @width.times do |x|
          current, y = {}, 0
          while y < @height
            first, surface = y, @surfaces[x * @height + y]
            y += 1
            y += 1 while y < @height && @surfaces[x * @height + y] == surface
            key = [surface, first, y]
            region = previous[key]
            if region
              region[:bounds][2] = x + 0.5
            else
              region = {surface: surface, bounds: [x - 0.5, first - 0.5, x + 0.5, y - 0.5]}
              regions << region
            end
            current[key] = region
          end
          previous = current
        end
        @walls = regions.select { |region| region[:surface].nil? }.map { |region| region[:bounds] }
        @surface_regions = regions.reject { |region| region[:surface].nil? }
      end

      def finite?(value)
        value.is_a?(Numeric) && value.real? && value.finite?
      end

      def cell_index(x, y)
        return nil unless contains?(x, y)
        cx, cy = (x + 0.5).floor, (y + 0.5).floor
        return nil unless cx.between?(0, @width - 1) && cy.between?(0, @height - 1)
        cx * @height + cy
      end
    end

    class LegacyMap < Map
      def initialize
        @id, @name, @width, @height = 'arena', 'Arena (legacy)', 32.0, 24.0
        @bounds = [0.0, 0.0, 32.0, 24.0]
        @walls = [[9.0, 7.0, 11.0, 9.0], [21.0, 15.0, 23.0, 17.0], [14.0, 11.0, 18.0, 13.0]]
        @spawns = [[2.0, 2.0], [30.0, 22.0], [2.0, 22.0], [30.0, 2.0],
          [16.0, 2.0], [16.0, 22.0], [2.0, 12.0], [30.0, 12.0]]
        @ambient, @entities, @doors, @warnings, @surface_regions, @data = [], [], [], [], [], {}
        instance_variables.each { |variable| Maps.deep_freeze(instance_variable_get(variable)) }
        freeze
      end

      def tile_at(_x, _y); nil; end
      def surface_at(_x, _y); nil; end

      def walkable?(x, y, radius = 0.35)
        return false unless contains?(x, y, radius)
        @walls.none? do |left, bottom, right, top|
          nearest_x, nearest_y = [[x, left].max, right].min, [[y, bottom].max, top].min
          Math.hypot(x - nearest_x, y - nearest_y) <= radius
        end
      end
    end
  end
end
