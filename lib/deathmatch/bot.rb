require_relative 'engine'
require_relative 'bot_levels'
require_relative 'bot_difficulty'
require_relative 'hill'

module GameRoomDeathmatch
  class Bot
    include BotDifficulty
    attr_reader :level
    PATROL = [[4.0, 4.0], [28.0, 4.0], [28.0, 20.0], [4.0, 20.0]].map(&:freeze).freeze
    SEARCH_SLICE = 128
    SEARCH_LIMIT = 16_384
    NEIGHBORS = [[1, 0], [0, 1], [-1, 0], [0, -1]].map(&:freeze).freeze

    def initialize(seat, level: 'hard', seed: 0, random: nil)
      @seat = seat
      @level = BotLevels::VALUES.include?(level) ? level : 'hard'
      @profile = BotLevels::PROFILES[@level]
      @random = random || Random.new(seed) if @profile
      @combat_time = 0.0
      @ignore_damage_before = -1.0
      @waypoint = seat.is_a?(Integer) ? seat % PATROL.length : 0
      @was_dead = false
      @navigation_time = 0.0
      @retry_at = 0.0
    end

    def input(engine, dt)
      return {} unless @seat.is_a?(Integer) && @seat >= 0 && @seat < engine.players.length
      begin
        dt = Float(dt)
      rescue ArgumentError, TypeError
        return {}
      end
      return {} unless dt.finite? && dt > 0
      @combat_time += [dt, Engine::MAX_DT].min if @profile
      player = engine.players[@seat]
      if player.health <= 0
        reset_combat(engine) if @profile
        @was_dead = true
        @trigger_time = 0.0
        return {}
      end
      if @was_dead
        reset_combat(engine) if @profile
        @was_dead = false
        points = engine.map ? engine.spawns : PATROL
        @waypoint = points.each_index.min_by { |i| Math.hypot(points[i][0] - player.x, points[i][1] - player.y) }
        @route = @search = nil
        @retry_at = 0.0
        return {}
      end
      prepare_weapon(engine, player)
      target = engine.players.each_with_index.select do |other, seat|
        seat != @seat && other.health > 0 && other.shield_left.zero? &&
          !(engine.respond_to?(:ally?) && engine.ally?(@seat, seat)) &&
          engine.line_clear?(player.x, player.y, other.x, other.y)
      end.map(&:first).min_by { |other| Math.hypot(other.x - player.x, other.y - player.y) }
      @navigation_time += [dt, Engine::MAX_DT].min
      @route = @search = nil if target
      x, y = target ? [target.x, target.y] : patrol_target(engine, player)
      distance = Math.hypot(x - player.x, y - player.y)
      angle = Math.atan2(x - player.x, y - player.y) * 180.0 / Math::PI
      delta = (angle - player.angle + 180.0) % 360.0 - 180.0
      weapon = engine.weapon(@seat)
      stopping_distance = target ? [6.0, weapon.range - 1.0].min : 0.5
      forward = delta.abs < 45.0 && distance > stopping_distance ? 1.0 : 0.0
      forward = 0.0 if engine.hill && Hill.inside?(player) && target && !Hill.inside?(target)
      if engine.map && !target
        forward = delta.abs < 5.0 && distance > 0.1 ? [distance / (Engine::MOVE_SPEED * [dt, Engine::MAX_DT].min), 1.0].min : 0.0
      end
      permitted = true
      delta, permitted = difficulty_aim(engine, target, delta) if @profile
      ready = permitted && !!target && delta.abs < 3.0 && player.reload_left.zero? &&
        distance <= weapon.range && (player.ammo > 0 || weapon.fire_mode == :melee)
      follow = target && @profile ? @profile.fetch(:follow, 1.0) : 1.0
      {forward: forward * follow, strafe: 0.0, turn: [[delta / (120.0 * [dt, Engine::MAX_DT].min), -follow].max, follow].min,
        fire: trigger(weapon, ready, [dt, Engine::MAX_DT].min)}
    end

    def health
      @profile&.[](:health)
    end

    private

    def trigger(weapon, ready, dt)
      @trigger_time = 0.0 if @trigger_weapon != weapon.id || !ready
      @trigger_weapon = weapon.id
      @trigger_rest = [@trigger_rest.to_f - dt, 0.0].max
      return false unless ready
      rate = @profile ? @profile.fetch(:fire_rate, 1.0) : 1.0
      return true if weapon.fire_mode == :auto && rate >= 1.0
      return false if @trigger_rest > 0
      hold = weapon.fire_interval
      hold += Engine::MELEE_WINDUP + Engine::MAX_SUBSTEP if weapon.fire_mode == :melee
      if @trigger_time.to_f >= hold
        @trigger_time = 0.0
        @trigger_rest = hold * (1.0 / rate - 1.0)
        false
      else
        @trigger_time = @trigger_time.to_f + dt
        true
      end
    end

    def prepare_weapon(engine, player)
      return unless player.reload_left.zero?
      inventory = engine.inventories[@seat]
      changed = @owned_mask && @owned_mask != inventory.owned_mask
      @owned_mask = inventory.owned_mask
      return unless player.ammo.zero? || (engine.weapon(@seat).fire_mode == :melee && changed)
      return if player.ammo.zero? && engine.command(@seat, 'reload')
      melee = nil
      start = engine.weapon(@seat).id
      Weapons::DATA.length.times do
        return unless engine.command(@seat, 'weapon_next')
        if engine.weapon(@seat).fire_mode == :melee
          melee ||= engine.weapon(@seat).id
        elsif player.ammo > 0 || inventory.can_reload?
          engine.command(@seat, 'reload') if player.ammo.zero?
          return
        end
        break if engine.weapon(@seat).id == start
      end
      Weapons::DATA.length.times do
        break if engine.weapon(@seat).id == melee
        engine.command(@seat, 'weapon_next')
      end
    end

    def map_patrol_target(engine, player)
      bounds = engine.map.respond_to?(:bounds) ? engine.map.bounds : [0.0, 0.0]
      @grid_origin = [bounds[0] + 0.5, bounds[1] + 0.5]
      points = engine.hill ? [Hill::CENTER] : engine.spawns
      @waypoint %= points.length
      if Math.hypot(points[@waypoint][0] - player.x, points[@waypoint][1] - player.y) < 0.8
        @waypoint = (@waypoint + (@seat.even? ? 1 : -1)) % points.length
        @route = @search = nil
      end
      goal = points[@waypoint]
      origin = [player.x, player.y]
      if @route
        @route.shift while !@route.empty? && Math.hypot(@route[0][0] - player.x, @route[0][1] - player.y) < 0.12
        return @route.first unless @route.empty?
        @route = nil
      end
      if @search
        advance_search(engine)
        return @route ? @route.first : origin
      end
      dx, dy = goal[0] - player.x, goal[1] - player.y
      scale = [8.0 / [Math.hypot(dx, dy), 0.001].max, 1.0].min
      direct = [player.x + dx * scale, player.y + dy * scale]
      return direct if path_clear?(engine, origin, direct)
      return origin if @navigation_time < @retry_at
      start = [(player.x - @grid_origin[0]).round, (player.y - @grid_origin[1]).round]
      finish = [(goal[0] - @grid_origin[0]).round, (goal[1] - @grid_origin[1]).round]
      if path_clear?(engine, origin, cell_center(start))
        @search = {open: [[0, start]], costs: {start => 0}, parents: {start => nil},
          closed: {}, finish: finish, goal: goal}
        advance_search(engine)
      else
        @retry_at = @navigation_time + 1.0
      end
      @route ? @route.first : origin
    end

    def cell_center(cell)
      [cell[0] + @grid_origin[0], cell[1] + @grid_origin[1]]
    end

    def path_clear?(engine, from, to)
      dx, dy = to[0] - from[0], to[1] - from[1]
      steps = [(Math.hypot(dx, dy) / 0.25).ceil, 1].max
      (1..steps).all? { |i| engine.walkable?(from[0] + dx * i / steps, from[1] + dy * i / steps) }
    end

    def advance_search(engine)
      search = @search
      SEARCH_SLICE.times do
        entry = search[:open].shift
        if !entry || search[:closed].length >= SEARCH_LIMIT
          @search = nil
        @waypoint = (@waypoint + (@seat.even? ? 1 : -1)) % engine.spawns.length
          @retry_at = @navigation_time + 1.0
          return
        end
        cell = entry[1]
        next if search[:closed][cell]
        search[:closed][cell] = true
        if cell == search[:finish]
          @route = []
          while cell
            @route << cell_center(cell)
            cell = search[:parents][cell]
          end
          @route.reverse!
          @route << search[:goal]
          @search = nil
          return
        end
        NEIGHBORS.each do |dx, dy|
          neighbor = [cell[0] + dx, cell[1] + dy]
          next unless neighbor[0] >= 0 && neighbor[1] >= 0 && neighbor[0] < engine.width && neighbor[1] < engine.height
          cost = search[:costs][cell] + 1
          next if search[:costs].key?(neighbor) && search[:costs][neighbor] <= cost
          next unless path_clear?(engine, cell_center(cell), cell_center(neighbor))
          search[:costs][neighbor] = cost
          search[:parents][neighbor] = cell
          score = cost + (neighbor[0] - search[:finish][0]).abs + (neighbor[1] - search[:finish][1]).abs
          index = search[:open].bsearch_index { |item| item[0] >= score } || search[:open].length
          search[:open].insert(index, [score, neighbor])
        end
      end
    end

    def patrol_target(engine, player)
      return map_patrol_target(engine, player) if engine.map
      x, y = PATROL[@waypoint]
      @waypoint = (@waypoint + (@seat.even? ? 1 : -1)) % PATROL.length if Math.hypot(x - player.x, y - player.y) < 0.8
      x, y = PATROL[@waypoint]
      unless engine.line_clear?(player.x, player.y, x, y)
        @waypoint = PATROL.each_index.select do |i|
          engine.line_clear?(player.x, player.y, *PATROL[i])
        end.min_by { |i| Math.hypot(PATROL[i][0] - player.x, PATROL[i][1] - player.y) } || @waypoint
      end
      PATROL[@waypoint]
    end
  end
end
