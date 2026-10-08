module GameRoomDeathmatch
  class LootCells
    include Enumerable

    attr_reader :length

    def initialize(regions)
      @length = 0
      @regions = regions.filter_map do |region|
        next unless region[:surface] && region[:surface] > 0
        left, bottom, right, top = region[:bounds].map(&:ceil)
        size = (right - left) * (top - bottom)
        next unless size > 0
        offset = @length
        @length += size
        [@length, offset, left, bottom, top - bottom].freeze
      end.freeze
      raise ArgumentError, 'loot map has no positive floor cells' if @length.zero?
      freeze
    end

    def fetch(index)
      raise IndexError, 'loot cell index out of range' unless index.is_a?(Integer) && index >= 0 && index < @length
      _, offset, left, bottom, height = @regions.bsearch { |region| region[0] > index }
      x, y = (index - offset).divmod(height)
      [left + x, bottom + y]
    end

    def each
      return enum_for(:each) unless block_given?
      @length.times { |index| yield fetch(index) }
    end
  end
end
