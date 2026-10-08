module GameRoomDeathmatch
  module Projectiles
    def projectile_snapshot
      (@arrows || {}).values.map do |arrow|
        distance, kind, = arrow[:done] ? [0.0, arrow[:kind]] : arrow_collision(arrow)
        [arrow[:id], arrow[:seat], arrow[:x].round(2), arrow[:y].round(2), kind,
          (distance / Professions.fetch('partisan')[:arrow_speed]).round(3), arrow[:done] ? 1 : 0]
      end
    end

    private

    def launch_arrow(seat, aim_offset)
      @arrows ||= {}
      @arrow_sequence = @arrow_sequence.to_i + 1
      player = @players[seat]
      angle = (player.angle + aim_offset) * Math::PI / 180.0
      @arrows[seat] = {id: @arrow_sequence, seat: seat, entry: @profession_entries&.[](seat),
        x: player.x, y: player.y, dx: Math.sin(angle), dy: Math.cos(angle),
        remaining: Weapons.fetch(13).range, done: false}
      @armed[seat] = false
    end

    def arrow_collision(arrow)
      x, y, dx, dy = arrow.values_at(:x, :y, :dx, :dy)
      wall = self.class.wall_distance(x, y, dx, dy, map: @map, doors: @doors)
      distance, kind = wall <= arrow[:remaining] ? [wall, 2] : [arrow[:remaining], 0]
      target = nil
      radius = Professions.fetch('partisan')[:arrow_radius]
      @players.each_with_index do |player, seat|
        next if seat == arrow[:seat] || player.health <= 0 || player.jump_left > 0 || ally?(arrow[:seat], seat)
        along = (player.x - x) * dx + (player.y - y) * dy
        across = ((player.x - x) * dy - (player.y - y) * dx).abs
        next if along < 0 || across > radius
        contact = [along - Math.sqrt(radius**2 - across**2), 0.0].max
        next unless contact < distance
        distance, kind, target = contact, 1, seat
      end
      [distance, kind, target]
    end

    def advance_arrows(dt)
      return unless @arrows
      @arrows.delete_if do |seat, arrow|
        invalid = @active && !@active[seat] || @profession_entries && @profession_entries[seat] != arrow[:entry]
        if invalid || arrow[:done]
          arrow[:tail] = countdown(arrow[:tail].to_f, dt)
          next invalid || arrow[:tail].zero?
        end
        distance, kind, target = arrow_collision(arrow)
        step = Professions.fetch('partisan')[:arrow_speed] * dt
        travelled = [step, distance].min
        arrow[:x] += arrow[:dx] * travelled
        arrow[:y] += arrow[:dy] * travelled
        arrow[:remaining] -= travelled
        if distance <= step + 1e-9
          finish_arrow(arrow, kind, target)
        end
        false
      end
    end

    def finish_arrow(arrow, kind, target)
      arrow[:kind], arrow[:done], arrow[:tail] = kind, true, 2.0
      arrow[:x] = arrow[:x].clamp(0.01, width - 0.01)
      arrow[:y] = arrow[:y].clamp(0.01, height - 0.01)
      return unless target && @players[target].shield_left.zero?
      damage(arrow[:seat], target, Weapons.fetch(13).damage, hit: 'arrow_damage', damage_weapon: 13)
      apply_poison(arrow[:seat], target)
    end

    def bow_ready(seat, selected: true)
      return if selected && weapon(seat).id != 13
      effect('bow_ready', seat) if @professions&.[](seat) == 'partisan' && @inventories[seat].ammo(13) > 0
    end
  end
end
