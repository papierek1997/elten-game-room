module GameRoomDeathmatch
  module EchoGeometry
    CELL_SIZE = 0.35
    EAR_HEIGHT = 1.60
    FOOT_HEIGHT = 0.02
    DOOR_HEIGHT = 2.05
    SOUND_SPEED = 343.0
    RANGE = 12 * CELL_SIZE
    MAX_TAPS = 8
    EPSILON = 1e-9

    def self.reflections(x, y, heading, step, map:, doors:)
      scene = Scene.new(x, y, map, doors)
      angle = heading * Math::PI / 180.0
      sine, cosine = Math.sin(angle), Math.cos(angle)
      foot = foot_offset(scene, sine, cosine, step)
      vertical = FOOT_HEIGHT - EAR_HEIGHT
      direct = Math.sqrt(foot[0] ** 2 + foot[1] ** 2 + vertical ** 2)
      taps = scene.faces.filter_map do |face|
        reflection(face, foot, direct, scene, sine, cosine)
      end
      taps.sort_by! { |tap| -tap[:gain] * (tap[:material] == :door ? 0.9 : 1.0) }
      {foot: direction(foot[0], foot[1], vertical, sine, cosine), taps: taps.first(MAX_TAPS)}
    end

    def self.foot_offset(scene, sine, cosine, step)
      forward = [0.25, [scene.clear_distance(0, 0, sine, cosine, 0.30) - 0.05, 0.0].max].min
      lateral = step.even? ? -0.05 : 0.05
      dx, dy = lateral * cosine + forward * sine, -lateral * sine + forward * cosine
      length = Math.hypot(dx, dy)
      clearance = scene.clear_distance(0, 0, dx / length, dy / length, length)
      scale = clearance < length ? [clearance - 0.05, 0.0].max / length : 1.0
      [dx * scale, dy * scale]
    end

    def self.reflection(face, foot, direct, scene, sine, cosine)
      axis, plane, low, high, normal, material = face
      return unless -plane * normal > EPSILON && (foot[axis] - plane) * normal > EPSILON
      image = foot.dup
      image[axis] = 2 * plane - image[axis]
      fraction = plane / image[axis]
      px, py = image[0] * fraction, image[1] * fraction
      along = axis.zero? ? py : px
      return unless along >= low - EPSILON && along <= high + EPSILON
      return if Math.hypot(px, py) > RANGE + EPSILON
      return unless scene.visible?(0, 0, px, py) && scene.visible?(foot[0], foot[1], px, py)
      vertical = FOOT_HEIGHT - EAR_HEIGHT
      height = EAR_HEIGHT + vertical * fraction
      material = :wall if material == :door && height > DOOR_HEIGHT
      length = Math.sqrt(image[0] ** 2 + image[1] ** 2 + vertical ** 2)
      {delay: (length - direct) / SOUND_SPEED,
       gain: direct / length * (material == :wall ? 0.95 : 1.0),
       position: direction(px, py, height - EAR_HEIGHT, sine, cosine), material: material,
       normal: direction(axis.zero? ? -normal : 0, axis.zero? ? 0 : -normal, 0, sine, cosine),
       distance: Math.hypot(px, py) / CELL_SIZE,
       frontal: axis.zero? ? -normal * sine > cosine.abs : -normal * cosine > sine.abs}
    end

    def self.direction(dx, dy, dz, sine, cosine)
      length = Math.sqrt(dx * dx + dy * dy + dz * dz)
      [(dx * cosine - dy * sine) / length, dz / length, -(dx * sine + dy * cosine) / length]
    end

    class Scene
      attr_reader :faces

      def initialize(x, y, map, doors)
        @x, @y = x, y
        @bounds = local_box(map.bounds)
        portals = door_boxes(doors)
        walls = map.walls.filter_map do |box|
          local = local_box(box)
          local if nearby?(local)
        end
        portals.each_key do |portal|
          walls = walls.flat_map { |box| subtract(box, portal) }
        end
        closed = portals.reject { |_box, open| open }.keys
        @obstacles = walls + closed
        faces = boundary_faces(portals.keys)
        walls.each { |box| faces.concat(box_faces(box, :wall)) }
        closed.each { |box| faces.concat(box_faces(box, :door)) }
        @faces = merge_faces(faces)
      end

      def visible?(ax, ay, bx, by)
        @obstacles.none? do |box|
          interval = intersection(ax, ay, bx - ax, by - ay, box, 1.0)
          interval && interval[0] < 1.0 - EPSILON && interval[1] > EPSILON
        end
      end

      def clear_distance(x, y, dx, dy, limit)
        [[x, dx, @bounds[0], @bounds[2]], [y, dy, @bounds[1], @bounds[3]]].each do |origin, direction, low, high|
          next if direction.abs < EPSILON
          distance = ((direction > 0 ? high : low) - origin) / direction
          limit = [limit, [distance, 0.0].max].min
        end
        @obstacles.each do |box|
          interval = intersection(x, y, dx, dy, box, limit)
          limit = interval[0] if interval
        end
        limit
      end

      private

      def local_box(box)
        [(box[0] - @x) * CELL_SIZE, (box[1] - @y) * CELL_SIZE,
         (box[2] - @x) * CELL_SIZE, (box[3] - @y) * CELL_SIZE]
      end

      def nearby?(box)
        distance_x = [box[0], 0.0, -box[2]].max
        distance_y = [box[1], 0.0, -box[3]].max
        distance_x * distance_x + distance_y * distance_y <= (RANGE + CELL_SIZE) ** 2
      end

      def door_boxes(doors)
        result = {}
        return result unless doors
        doors.definitions.each_with_index do |door, index|
          x, y = door.values_at(:x, :y)
          box = local_box([x - 0.5, y - 0.5, x + 0.5, y + 0.5])
          next unless nearby?(box)
          open = doors.open?(index)
          result[box] = result.key?(box) ? result[box] && open : open
        end
        result
      end

      def subtract(box, portal)
        left, bottom = [box[0], portal[0]].max, [box[1], portal[1]].max
        right, top = [box[2], portal[2]].min, [box[3], portal[3]].min
        return [box] if left >= right || bottom >= top
        pieces = [[box[0], box[1], left, box[3]], [right, box[1], box[2], box[3]],
          [left, box[1], right, bottom], [left, top, right, box[3]]]
        pieces.select { |x0, y0, x1, y1| x0 < x1 && y0 < y1 }
      end

      def box_faces(box, material, orientation = 1)
        left, bottom, right, top = box
        [[0, left, bottom, top, -orientation, material], [0, right, bottom, top, orientation, material],
         [1, bottom, left, right, -orientation, material], [1, top, left, right, orientation, material]]
      end

      def boundary_faces(portals)
        faces = box_faces(@bounds, :wall, -1)
        portals.each do |box|
          faces = faces.flat_map do |face|
            axis, plane, low, high, normal, material = face
            next [face] unless plane >= box[axis] - EPSILON && plane <= box[axis + 2] + EPSILON
            other = 1 - axis
            first, last = [low, box[other]].max, [high, box[other + 2]].min
            next [face] if first >= last
            pieces = [[axis, plane, low, first, normal, material], [axis, plane, last, high, normal, material]]
            pieces.select { |item| item[2] < item[3] }
          end
        end
        faces
      end

      def merge_faces(faces)
        faces.select! { |axis, plane, _low, _high, normal, _material| -plane * normal > EPSILON && plane.abs <= RANGE + EPSILON }
        groups = faces.group_by { |axis, plane, _low, _high, normal, material| [axis, plane, normal, material] }
        groups.flat_map do |_key, segments|
          merged = []
          segments.sort_by { |face| face[2] }.each do |face|
            if !merged.empty? && face[2] <= merged[-1][3] + EPSILON
              merged[-1][3] = [merged[-1][3], face[3]].max
            else
              merged << face.dup
            end
          end
          merged
        end
      end

      def intersection(x, y, dx, dy, box, limit)
        near, far = 0.0, limit
        [[x, dx, box[0], box[2]], [y, dy, box[1], box[3]]].each do |origin, direction, low, high|
          if direction.abs < EPSILON
            return if origin < low - EPSILON || origin > high + EPSILON
          else
            first, last = (low - origin) / direction, (high - origin) / direction
            first, last = last, first if first > last
            near, far = [near, first].max, [far, last].min
            return if near > far + EPSILON
          end
        end
        [near, far]
      end
    end
  end
end
