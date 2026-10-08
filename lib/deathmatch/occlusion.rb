require_relative 'maps'

module GameRoomDeathmatch
  class Occlusion
    DOOR_UNITS = 0.5
    CACHE_LIMIT = 1024
    QUANTUM = 8.0
    MAX_CELLS = 4096

    def initialize(map, doors, pillars: [])
      @doors = doors
      @grid = map.respond_to?(:solid_cell?) && !map.is_a?(Maps::LegacyMap) ? map : nil
      @rects = if @grid then []
      elsif map.nil? then Array(pillars)
      elsif map.respond_to?(:walls) then Array(map.walls)
      else []
      end
      @door_cells = {}
      Array(doors&.definitions).each_with_index do |door, index|
        (@door_cells[[door[:x], door[:y]]] ||= []) << index
      end
      @cache, @version = {}, nil
    end

    def units(x1, y1, x2, y2, version = nil)
      return 0.0 unless [x1, y1, x2, y2].all? { |value| value.is_a?(Numeric) && value.finite? }
      @cache.clear if version != @version || @cache.size >= CACHE_LIMIT
      @version = version
      key = [x1, y1, x2, y2].map { |value| (value * QUANTUM).round }
      @cache[key] ||= measure(x1, y1, x2, y2)
    end

    def measure(x1, y1, x2, y2)
      walls, doors = @grid ? grid(x1, y1, x2, y2) : rectangles(x1, y1, x2, y2)
      walls + DOOR_UNITS * doors
    end

    private

    def grid(x1, y1, x2, y2)
      u, v = x1 + 0.5, y1 + 0.5
      du, dv = x2 - x1, y2 - y1
      length = Math.hypot(du, dv)
      return [0.0, 0] if length < 1e-9
      i, j = u.floor, v.floor
      first, last = [i, j], [(x2 + 0.5).floor, (y2 + 0.5).floor]
      step_i, step_j = du > 0 ? 1 : -1, dv > 0 ? 1 : -1
      next_i = du.zero? ? Float::INFINITY : (du > 0 ? i + 1 - u : u - i) / du.abs
      next_j = dv.zero? ? Float::INFINITY : (dv > 0 ? j + 1 - v : v - j) / dv.abs
      delta_i = du.zero? ? Float::INFINITY : 1.0 / du.abs
      delta_j = dv.zero? ? Float::INFINITY : 1.0 / dv.abs
      t, walls, doors = 0.0, 0.0, 0
      MAX_CELLS.times do
        exit_t = [next_i, next_j, 1.0].min
        cell = [i, j]
        if cell != first && cell != last && exit_t - t > 1e-9
          if @grid.solid_cell?(i, j)
            walls += (exit_t - t) * length
          elsif closed_door?(cell)
            doors += 1
          end
        end
        break if exit_t >= 1.0 || cell == last
        if next_i < next_j
          i += step_i
          t = next_i
          next_i += delta_i
        else
          j += step_j
          t = next_j
          next_j += delta_j
        end
      end
      [walls, doors]
    end

    def closed_door?(cell)
      indices = @door_cells[cell]
      indices && @doors && indices.any? { |index| !@doors.open?(index) }
    end

    def rectangles(x1, y1, x2, y2)
      dx, dy = x2 - x1, y2 - y1
      length = Math.hypot(dx, dy)
      return [0.0, 0] if length < 1e-9
      walls = @rects.sum do |left, bottom, right, top|
        near, far = 0.0, 1.0
        [[x1, dx, left, right], [y1, dy, bottom, top]].each do |origin, direction, low, high|
          if direction.zero?
            far = -1.0 unless origin > low && origin < high
          else
            enter, leave = [(low - origin) / direction, (high - origin) / direction].minmax
            near, far = [near, enter].max, [far, leave].min
          end
        end
        near < far ? (far - near) * length : 0.0
      end
      [walls, 0]
    end
  end
end
