# frozen_string_literal: true
require_relative 'tiles'
require_relative '../../lib/game_random'

module GameRoomMahjong
  class Solitaire
    Position = Struct.new(:x, :y, :level, keyword_init: true)
    Deal = Struct.new(:game, :solution, keyword_init: true)
    LAYOUTS = %w[flat terraces].freeze
    SIDES = [[], [:left], [:right], [:left, :right]].each(&:freeze).freeze
    attr_reader :positions, :tiles, :remaining

    # Geometry is independent of the tile faces and of which pairs have been
    # removed. Record each tile's possible blockers once, not once per move.
    class Geometry
      attr_reader :positions, :slots, :full_mask

      def initialize(positions)
        unless positions.is_a?(Array) && positions.length.between?(2, 144) && positions.length.even? &&
            positions.all? { |p| p.is_a?(Position) && [p.x, p.y, p.level].all? { |v| v.is_a?(Integer) && v.between?(0, 64) } }
          raise ArgumentError, 'Invalid solitaire positions'
        end
        @positions = positions.map { |p| p.dup.freeze }.freeze
        @slots = positions.each_index.to_a.freeze
        @full_mask = (1 << positions.length) - 1
        @blockers = @positions.map.with_index do |p, slot|
          above = left = right = 0
          @positions.each_with_index do |other, i|
            next if i == slot || (other.y - p.y).abs >= 2
            dx = other.x - p.x
            if other.level == p.level
              raise ArgumentError, 'Overlapping tiles in the same layer' if dx.abs < 2
              left |= 1 << i if dx == -2
              right |= 1 << i if dx == 2
            elsif other.level > p.level && dx.abs < 2
              above |= 1 << i
            end
          end
          [above, left, right].freeze
        end.freeze
        freeze
      end

      def covered?(slot, occupied)
        !(@blockers.fetch(slot)[0] & occupied).zero?
      end

      def sides(slot, occupied)
        _, left, right = @blockers.fetch(slot)
        SIDES[((left & occupied).zero? ? 1 : 0) + ((right & occupied).zero? ? 2 : 0)]
      end

      def free?(slot, occupied)
        !covered?(slot, occupied) && !sides(slot, occupied).empty?
      end
    end
    private_constant :Geometry

    def self.layout(name)
      layers = case name
      when 'flat' then [[12, 12, 0, 0, 0]]
      when 'terraces' then [[12, 8, 0, 0, 0], [6, 6, 6, 2, 1], [4, 3, 8, 5, 2]]
      else raise ArgumentError, 'Unknown solitaire layout'
      end
      layers.flat_map do |width, height, left, top, level|
        Array.new(height) do |row|
          Array.new(width) { |column| Position.new(x: left + 2 * column, y: top + 2 * row, level: level).freeze }
        end.flatten
      end.freeze
    end

    # Assign pairs along a geometrically legal removal order. This proves that
    # a fresh puzzle can be solved, without claiming every later choice wins.
    def self.deal(seed:, layout: 'terraces')
      raise ArgumentError, 'Invalid solitaire seed' unless seed.is_a?(Integer) && seed.between?(0, (1 << 63) - 1)
      raise ArgumentError, 'Unknown solitaire layout' unless LAYOUTS.include?(layout)
      @layouts ||= {}
      geometry = @layouts[layout] ||= Geometry.new(self.layout(layout))
      positions = geometry.positions
      random = Random.new(seed)
      pairs = (0...136).each_slice(2).to_a + [[136, 137], [138, 139], [140, 141], [142, 143]]
      pairs = GameRoomRandom.shuffle(pairs, random: random)
      assigned = Array.new(144)
      solution = []
      remaining = geometry.slots
      occupied = geometry.full_mask
      until remaining.empty?
        highest = remaining.max_by { |slot| positions[slot].level }
        level = positions[highest].level
        free = remaining.select { |slot| positions[slot].level == level && geometry.free?(slot, occupied) }
        raise 'Solitaire layout has no complete removal order' if free.length < 2
        selected = GameRoomRandom.shuffle(free, random: random).first(2)
        pair = pairs.fetch(solution.length)
        selected.each_with_index { |slot, index| assigned[slot] = pair[index] }
        solution << selected.freeze
        selected.each { |slot| occupied ^= 1 << slot }
        remaining -= selected
      end
      game = allocate.send(:initialize_board, geometry, assigned.freeze, geometry.slots, geometry.full_mask)
      Deal.new(game: game, solution: solution.freeze).freeze
    end

    def initialize(positions:, tiles:, remaining: nil)
      geometry = Geometry.new(positions)
      raise ArgumentError, 'Invalid solitaire tile list' unless tiles.is_a?(Array) && tiles.length == positions.length && tiles.uniq.length == tiles.length
      tiles.each { |tile| Tiles.kind(tile) }
      remaining ||= positions.each_index.to_a
      unless remaining.is_a?(Array) && remaining.uniq.length == remaining.length && remaining.length.even? &&
          remaining.all? { |slot| slot.is_a?(Integer) && slot.between?(0, positions.length - 1) }
        raise ArgumentError, 'Invalid remaining solitaire slots'
      end
      initialize_board(geometry, tiles.dup.freeze, remaining.sort.freeze, remaining.reduce(0) { |mask, i| mask | (1 << i) })
    end

    def occupied?(slot)
      slot.is_a?(Integer) && slot.between?(0, positions.size - 1) && @occupied[slot] == 1
    end

    def free?(slot)
      occupied?(slot) && @geometry.free?(slot, @occupied)
    end

    def open_sides(slot)
      occupied?(slot) ? @geometry.sides(slot, @occupied) : SIDES[0]
    end

    def covered?(slot)
      occupied?(slot) && @geometry.covered?(slot, @occupied)
    end

    def free_slots
      remaining.select { |slot| free?(slot) }
    end

    def pairs
      free_slots.combination(2).select { |first, second| Tiles.match?(tiles[first], tiles[second]) }
    end

    def remove(first, second)
      unless first != second && free?(first) && free?(second) && Tiles.match?(tiles.fetch(first), tiles.fetch(second))
        raise ArgumentError, 'Only two free matching tiles can be removed'
      end
      next_board(remaining - [first, second], @occupied ^ (1 << first) ^ (1 << second))
    end

    def restore_pair(first, second)
      unless [first, second].all? { |i| i.is_a?(Integer) && i.between?(0, tiles.size - 1) && !occupied?(i) } &&
          Tiles.match?(tiles[first], tiles[second])
        raise ArgumentError, 'Only a removed matching pair can be restored'
      end
      next_board((remaining + [first, second]).sort, @occupied | (1 << first) | (1 << second))
    end

    def finished?
      remaining.empty?
    end

    def blocked?
      return false if finished?
      # Progress needs a yes/no answer, not the list of every pair. Flowers
      # and seasons use the same matching rule as an actual removal.
      seen = {}
      remaining.each do |slot|
        next unless @geometry.free?(slot, @occupied)
        key = Tiles.matching_key(tiles[slot])
        return false if seen[key]
        seen[key] = true
      end
      true
    end

    private

    def next_board(slots, occupied)
      self.class.allocate.send(:initialize_board, @geometry, tiles, slots.freeze, occupied)
    end

    def initialize_board(geometry, tiles, remaining, occupied)
      @geometry, @positions, @tiles, @remaining, @occupied = geometry, geometry.positions, tiles, remaining, occupied
      freeze
    end
  end
end
