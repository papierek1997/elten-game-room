module GameRoomDeathmatch
  module Raycast
    def self.box_distance(x, y, dx, dy, left, bottom, right, top, limit, forward = false)
      near, far = 0.0, Float::INFINITY
      if dx.zero?
        return limit if x < left || x > right
      else
        first, last = (left - x) / dx, (right - x) / dx
        first, last = last, first if first > last
        near = first if first > near
        far = last if last < far
        return limit if near > far || near >= limit
      end
      if dy.zero?
        return limit if y < bottom || y > top
      else
        first, last = (bottom - y) / dy, (top - y) / dy
        first, last = last, first if first > last
        near = first if first > near
        far = last if last < far
      end
      return limit if near > far || near >= limit || (forward && far <= 0)
      near
    end
  end
end
