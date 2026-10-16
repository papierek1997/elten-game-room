require_relative 'raycast'

module GameRoomDeathmatch
  class Doors
    # Port clock: 101 original updates at an assumed 16 ms per update.
    CLOSE_AFTER = 1.616

    attr_reader :definitions

    def initialize(map)
      @definitions = []
      offset = 0
      (map.data[:tile_runs] || []).each do |token, count|
        if token == '-1'
          count.times do |index|
            cell = offset + index
            @definitions << {x: cell / map.height, y: cell % map.height, label: 'default'.freeze}.freeze
          end
        end
        offset += count
      end
      map.doors.each do |door|
        @definitions << {x: door[:x], y: door[:y], label: door[:label].dup.freeze}.freeze
      end
      @definitions.freeze
      @open = Array.new(@definitions.length, false)
      @elapsed = Array.new(@definitions.length, 0.0)
    end

    def open?(index)
      index.is_a?(Integer) && index >= 0 && @open[index] == true
    end

    def enter(x, y)
      return [] unless finite?(x) && finite?(y)
      cx, cy = (x + 0.5).floor, (y + 0.5).floor
      opened = []
      @definitions.each_with_index do |door, index|
        next if @open[index] || door[:x] != cx || door[:y] != cy
        @open[index] = true
        @elapsed[index] = 0.0
        opened << index
      end
      opened
    end

    def advance(dt)
      return [] unless finite?(dt) && dt > 0
      closed = []
      @open.each_index do |index|
        next unless @open[index] && @elapsed[index]
        @elapsed[index] += dt
        next if @elapsed[index] + 1e-12 < CLOSE_AFTER
        @open[index] = false
        closed << index
      end
      closed
    end

    def state
      return '' if @definitions.empty?
      mask = 0
      @open.each_index { |index| mask |= 1 << index if @open[index] }
      mask.to_s(16).rjust((@definitions.length + 3) / 4, '0')
    end

    def valid_state?(value)
      return false unless value.is_a?(String) && value.bytesize == (@definitions.length + 3) / 4
      return false unless value.b.match?(/\A[0-9a-f]*\z/)
      (value.b.to_i(16) >> @definitions.length).zero?
    end

    def apply_state(value)
      return false unless valid_state?(value)
      mask = value.b.to_i(16)
      @open = @definitions.each_index.map { |index| mask[index] == 1 }
      @elapsed = Array.new(@definitions.length)
      true
    end

    def ray_distance(x, y, dx, dy, include_open: false)
      return Float::INFINITY unless [x, y, dx, dy].all? { |value| finite?(value) }
      length = Math.hypot(dx, dy)
      return Float::INFINITY unless length > 0 && length.finite?
      dx, dy = dx / length, dy / length
      distance = Float::INFINITY
      cx, cy = (x + 0.5).floor, (y + 0.5).floor
      @definitions.each_with_index do |door, index|
        next if @open[index] && !include_open
        # RTR tests the projectile after advancing, not in its starting door cell.
        next if include_open && door[:x] == cx && door[:y] == cy
        distance = Raycast.box_distance(x, y, dx, dy, door[:x] - 0.5, door[:y] - 0.5,
          door[:x] + 0.5, door[:y] + 0.5, distance, include_open)
      end
      distance
    end

    private

    def finite?(value)
      value.is_a?(Numeric) && value.real? && value.finite?
    end
  end
end
