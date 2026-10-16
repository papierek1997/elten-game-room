require_relative 'bot'

module GameRoomDeathmatch
  # A moving practice target. Uses the ordinary movement, jump and collision
  # rules, but never calls the attacking bot's weapon or combat decisions.
  class TrainingBot < Bot
    attr_reader :target_seat

    def initialize(seat, human_seats:, seed: 0)
      super(seat, level: 'training', seed: seed)
      self.human_seats = human_seats
      @random = Random.new(seed)
      @clock = 0.0
      @direction = @random.rand(2).zero? ? -1 : 1
      @switch_at = 1.0
      @decision_at = 0.0
      @jump_at = 2.5 + @random.rand * 2.5
      @life = nil
    end

    def human_seats=(seats)
      @human_seats = seats.dup.freeze
    end

    def input(engine, dt)
      neutral = {forward: 0.0, strafe: 0.0, turn: 0.0, fire: false}
      return neutral unless dt.is_a?(Numeric) && dt.real? && dt.finite? && dt > 0
      player = engine.players[@seat]
      return neutral unless player
      dt = [dt, 0.1].min
      @clock += dt
      @navigation_time += dt
      life = [player.deaths, player.health > 0]
      if @life != life
        @life = life
        @route = @search = nil
        return neutral
      end
      return neutral if player.health <= 0
      candidates = @human_seats.select do |seat|
        target = engine.players[seat]
        seat != @seat && target && target.health > 0 && !engine.ally?(@seat, seat)
      end
      unless candidates.include?(@target_seat)
        @target_seat = candidates.min_by do |seat|
          target = engine.players[seat]
          Math.hypot(target.x - player.x, target.y - player.y)
        end
        @route = @search = @goal = nil
        @retry_at = 0.0
      end
      return neutral unless @target_seat
      target = engine.players[@target_seat]
      dx, dy = target.x - player.x, target.y - player.y
      distance = Math.hypot(dx, dy)
      clear = engine.line_clear?(player.x, player.y, target.x, target.y)
      if !clear || !path_clear?(engine, [player.x, player.y], [target.x, target.y])
        goal = approach_point(engine, player, target)
        return controls(player, goal[0] - player.x, goal[1] - player.y, dt)
      end
      @route = @search = nil
      outward_x, outward_y = distance > 0.001 ? [-dx / distance, -dy / distance] : [1.0, 0.0]
      tangent_x, tangent_y = outward_y, -outward_x
      if @clock >= @switch_at
        @direction *= -1
        @switch_at = @clock + 0.7 + @random.rand
      end
      if @clock >= @decision_at
        @decision_at = @clock + 0.18 + @random.rand * 0.1
        angle = target.angle * Math::PI / 180.0
        lateral = -dx * Math.cos(angle) + dy * Math.sin(angle)
        in_front = -dx * Math.sin(angle) - dy * Math.cos(angle)
        if in_front > 0 && lateral.abs < 1.2 && lateral.abs > 0.05
          drift = tangent_x * Math.cos(angle) - tangent_y * Math.sin(angle)
          @direction = lateral * drift < 0 ? -1 : 1
        end
      end
      radial = [[(7.0 - distance) / 2.0, -1.0].max, 1.0].min
      tangent = distance > 11.0 ? 0.2 : 1.0
      vx = outward_x * radial + tangent_x * @direction * tangent
      vy = outward_y * radial + tangent_y * @direction * tangent
      unless movement_clear?(engine, player, vx, vy)
        alternative_x = outward_x * radial - tangent_x * @direction * tangent
        alternative_y = outward_y * radial - tangent_y * @direction * tangent
        if movement_clear?(engine, player, alternative_x, alternative_y)
          @direction *= -1
          vx, vy = alternative_x, alternative_y
        else
          vx, vy = movement_clear?(engine, player, dx, dy) ? [dx, dy] : [0.0, 0.0]
        end
      end
      if distance < 13 && @clock >= @jump_at && engine.command(@seat, 'jump')
        @jump_at = @clock + 2.5 + @random.rand * 2.5
      end
      controls(player, vx, vy, dt, facing: [dx, dy])
    end

    private

    def controls(player, vx, vy, dt, facing: nil)
      facing ||= [vx, vy]
      heading = Math.atan2(facing[0], facing[1]) * 180.0 / Math::PI
      delta = (heading - player.angle + 180.0) % 360.0 - 180.0
      turn = [[delta / (120.0 * dt), -1.0].max, 1.0].min
      # Convert the desired world-space sidestep at the middle of this turn;
      # the engine still applies its own speed and collision checks.
      angle = (player.angle + turn * 120.0 * dt / 2.0) * Math::PI / 180.0
      length = [Math.hypot(vx, vy), 1.0].max
      {forward: (vx * Math.sin(angle) + vy * Math.cos(angle)) / length,
        strafe: (vx * Math.cos(angle) - vy * Math.sin(angle)) / length,
        turn: turn, fire: false}
    end

    def movement_clear?(engine, player, vx, vy)
      length = Math.hypot(vx, vy)
      return true if length < 0.001
      path_clear?(engine, [player.x, player.y], [player.x + vx / length * 0.7, player.y + vy / length * 0.7])
    end

    def approach_point(engine, player, target)
      origin, goal = [player.x, player.y], [target.x, target.y]
      return goal if path_clear?(engine, origin, goal)
      if @goal && Math.hypot(goal[0] - @goal[0], goal[1] - @goal[1]) > 2.0
        @route = @search = nil
      end
      @route&.shift while @route && !@route.empty? && Math.hypot(@route[0][0] - player.x, @route[0][1] - player.y) < 0.2
      return @route.first if @route && !@route.empty?
      @route = nil
      if @search
        advance_search(engine)
      elsif @navigation_time >= @retry_at
        bounds = engine.bounds
        @grid_origin = [bounds[0] + 0.5, bounds[1] + 0.5]
        start = [(player.x - @grid_origin[0]).round, (player.y - @grid_origin[1]).round]
        finish = [(target.x - @grid_origin[0]).round, (target.y - @grid_origin[1]).round]
        @goal = goal
        @search = {open: [[0, start]], costs: {start => 0}, parents: {start => nil}, closed: {}, finish: finish, goal: goal}
        advance_search(engine)
      end
      @route && !@route.empty? ? @route.first : origin
    end
  end
end
