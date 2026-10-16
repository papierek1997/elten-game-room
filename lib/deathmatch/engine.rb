require_relative 'weapons'
require_relative 'presents'
require_relative 'doors'
require_relative 'profession_combat'
require_relative 'projectiles'
require_relative 'damage_credit'
require_relative 'activity_credit'

module GameRoomDeathmatch
  Player = Struct.new(:x, :y, :angle, :health, :ammo, :reload_left, :respawn_left,
    :shield_left, :kills, :deaths, :jump_left, :jump_cooldown)

  class Engine
    include ProfessionCombat
    include Projectiles
    WIDTH = 32.0
    HEIGHT = 24.0
    PLAYER_RADIUS = 0.35
    MOVE_SPEED = 6.0
    SHOT_DAMAGE = 7
    SHOT_RANGE = 20.0
    RADAR_RANGE = 40.0
    RADAR_BACK_RANGE = 10.0
    MAGAZINE_SIZE = 50
    FIRE_INTERVAL = 10 * 0.016
    RELOAD_TIME = 201 * 0.016
    MELEE_WINDUP = 9 * 0.016
    RESPAWN_TIME = 8.0
    JUMP_TIME = 41 * 0.016
    JUMP_RECOVERY = 26 * 0.016
    MAX_PLAYERS = 8
    MAX_DT = 1.0
    MAX_SUBSTEP = 0.01
    WALL_SLIDE_MIN = 0.25
    FIRE_TOLERANCE = 0.05
    PILLARS = [[9.0, 7.0, 11.0, 9.0], [21.0, 15.0, 23.0, 17.0],
      [14.0, 11.0, 18.0, 13.0]].map(&:freeze).freeze
    SPAWNS = [[2.0, 2.0], [30.0, 22.0], [2.0, 22.0], [30.0, 2.0],
      [16.0, 2.0], [16.0, 22.0], [2.0, 12.0], [30.0, 12.0]].map(&:freeze).freeze

    attr_reader :players, :kill_sequence, :map, :presents, :inventories, :doors, :teams, :elapsed_time, :frame_aim_target
    attr_accessor :match_log, :activity_credit, :hill

    def initialize(player_count:, scores: nil, deaths: nil, kill_sequence: 0, map: nil, seed: 0)
      @map = map
      @doors = Doors.new(map) if map&.respond_to?(:data) && map.respond_to?(:doors)
      player_count = bounded(player_count, 2, MAX_PLAYERS).to_i
      scores = [] unless scores.is_a?(Array) || scores.is_a?(Hash)
      deaths = [] unless deaths.is_a?(Array) || deaths.is_a?(Hash)
      @presents = Presents.new(map, random: Random.new(seed))
      @ricochet_seed = seed
      @inventories = Array.new(player_count) { Inventory.new }
      @effects, @ricochets = [], []
      @damage_sources = Array.new(MAX_PLAYERS) { {} }
      @damage_credit = DamageCredit.new
      @elapsed_time = 0.0
      @effect_sequence = 0
      @step_distances = Array.new(player_count, 0.0)
      @bump_cooldowns = Array.new(player_count, 0.0)
      @kills = []
      @needs_release = Array.new(player_count, false)
      @cooldowns = Array.new(player_count, 0.0)
      @armed = Array.new(player_count, true)
      @command_fire = Array.new(player_count, false)
      @melee_left = Array.new(player_count)
      @queued_shots = Array.new(player_count)
      @reloads = Array.new(player_count) { Array.new(Weapons::DATA.length, 0.0) }
      @weapon_cooldowns = Array.new(player_count) { Array.new(Weapons::DATA.length, 0.0) }
      @kill_sequence = bounded(kill_sequence, 0, 2_147_483_647).to_i
      @players = Array.new(player_count) do |seat|
        x, y = spawns[seat]
        Player.new(x, y, 0.0, 100, MAGAZINE_SIZE, 0.0, 0.0, 1.5,
          bounded(scores[seat], 0, 1_000_000).to_i, bounded(deaths[seat], 0, 1_000_000).to_i, 0.0, 0.0)
      end
      @players.each_index { |seat| effect('spawn', seat) }
    end

    def assign_teams(teams)
      return false unless teams.nil? || teams.is_a?(Array) && teams.length == @players.length && teams.all? { |team| team == 0 || team == 1 }
      @teams = teams&.dup&.freeze
      true
    end

    def damage_sources(seat)
      @damage_sources.fetch(seat).dup
    end

    def configure_lives(lives, deaths)
      @death_limits = lives.each_index.map { |seat| deaths.fetch(seat) + lives.fetch(seat) }
      @players.each_with_index do |player, seat|
        next if remaining_lives(seat) > 0
        player.health, player.respawn_left = 0, 0.0
      end
    end

    def configure_seats(state)
      @active = state.fetch(:active).dup
      @seat_resets ||= state.fetch(:seat_resets).dup
      @players.each_with_index do |player, seat|
        token = state[:seat_resets][seat]
        if token && @seat_resets[seat] != token
          @damage_credit.replace_seat(seat)
          @activity_credit&.replace_seat(seat)
          player.kills, player.deaths = state[:scores][seat], state[:deaths][seat]
          respawn(seat)
          player.health = 0 if @professions && @professions[seat].nil?
          @seat_resets[seat] = token
        end
        next if @active[seat]
        @damage_credit.replace_seat(seat)
        @activity_credit&.replace_seat(seat)
        player.health, player.respawn_left = 0, 0.0
        player.kills = player.deaths = 0
        @queued_shots[seat] = @melee_left[seat] = nil
        @command_fire[seat] = false
      end
      @effects.reject! { |effect| !@active[effect[2]] && self.class.character_effect?(effect) }
    end

    def health_override(seat, value)
      @health_overrides ||= {}
      return if @health_overrides[seat] == value
      @health_overrides[seat] = value
      player = @players[seat]
      player.health = max_health(seat) if player && player.health > 0
    end

    def max_health(seat)
      @health_overrides&.[](seat) || profession_data(seat)[:health]
    end

    def self.character_effect?(effect)
      !%w[door_open door_close loot_spawn].include?(effect[1])
    end

    def remaining_lives(seat)
      @death_limits ? [@death_limits.fetch(seat) - @players.fetch(seat).deaths, 0].max : nil
    end

    def round_complete?
      @death_limits && @players.each_index.count { |seat| remaining_lives(seat) > 0 } <= 1
    end

    def ally?(seat, other)
      self.class.allies?(@teams, seat, other)
    end

    def self.allies?(teams, seat, other)
      !!teams && seat != other && !teams[seat].nil? && teams[seat] == teams[other]
    end

    def add_player
      return nil if @players.length >= MAX_PLAYERS
      seat = @players.length
      @inventories << Inventory.new
      @players << Player.new(0.0, 0.0, 0.0, 0, MAGAZINE_SIZE, 0.0, 0.0, 1.5, 0, 0, 0.0, 0.0)
      @step_distances << 0.0
      @bump_cooldowns << 0.0
      @needs_release << false
      @cooldowns << 0.0
      @armed << true
      @command_fire << false
      @melee_left << nil
      @queued_shots << nil
      @reloads << Array.new(Weapons::DATA.length, 0.0)
      @weapon_cooldowns << Array.new(Weapons::DATA.length, 0.0)
      respawn(seat)
      seat
    end

    def step(dt, inputs: {}, aim_seat: nil)
      @frame_aim_target = nil
      remaining = bounded(dt, 0.0, MAX_DT)
      inputs = {} unless inputs.is_a?(Hash)
      while remaining > 0.000000001
        slice = [remaining, MAX_SUBSTEP].min
        @elapsed_time += slice
        advance_frame(slice, inputs, aim_seat)
        remaining -= slice
      end
      self
    end

    def advance_frame(dt, inputs, aim_seat)
      @doors&.advance(dt)&.each { |index| door_effect('door_close', 0, index) }
      inactive = @players.map { |player| player.health <= 0 }
      @players.each_index { |seat| advance_player_state(seat, dt, inactive[seat]) }
      @players.each_with_index do |player, seat|
        next if inactive[seat] || player.health <= 0
        input = inputs[seat].is_a?(Hash) ? inputs[seat] : {}
        next if advance_dash(seat, dt)
        if @needs_release[seat]
          @needs_release[seat] = false if [:forward, :strafe, :turn].all? { |key| axis(input[key]).zero? } && input[:fire] != true
          next
        end
        player.angle = (player.angle + axis(input[:turn]) * 120.0 * dt) % 360.0
        forward = axis(input[:forward])
        strafe = axis(input[:strafe])
        length = [Math.hypot(forward, strafe), 1.0].max
        angle = player.angle * Math::PI / 180.0
        dx = (Math.sin(angle) * forward + Math.cos(angle) * strafe) * profession_speed(seat) * dt / length
        dy = (Math.cos(angle) * forward - Math.sin(angle) * strafe) * profession_speed(seat) * dt / length
        old_x, old_y = player.x, player.y
        blocked = false
        boundary = false
        slices = [(Math.hypot(dx, dy) / 0.1).ceil, 1].max
        step_x, step_y = dx / slices, dy / slices
        step = Math.hypot(step_x, step_y)
        slices.times do
          moved_x = walkable?(player.x + step_x, player.y)
          if moved_x
            player.x += step_x
          else
            blocked = true
            boundary ||= player.x + step_x < bounds[0] + PLAYER_RADIUS || player.x + step_x > bounds[2] - PLAYER_RADIUS
          end
          slide_y = !moved_x && step_y.abs > step * WALL_SLIDE_MIN ? step * (step_y <=> 0) : step_y
          if walkable?(player.x, player.y + slide_y)
            player.y += slide_y
          elsif slide_y != step_y && walkable?(player.x, player.y + step_y)
            player.y += step_y
          else
            blocked = true
            boundary ||= player.y + slide_y < bounds[1] + PLAYER_RADIUS || player.y + slide_y > bounds[3] - PLAYER_RADIUS
            if moved_x && step_x.abs > step * WALL_SLIDE_MIN
              extra = (step - step_x.abs) * (step_x <=> 0)
              player.x += extra if walkable?(player.x + extra, player.y)
            end
          end
        end
        if @doors && (player.x != old_x || player.y != old_y)
          @doors.enter(player.x, player.y).each { |index| door_effect('door_open', seat, index) }
        end
        if player.jump_left.zero?
          @step_distances[seat] += Math.hypot(player.x - old_x, player.y - old_y)
          if @step_distances[seat] >= 1.6
            @step_distances[seat] %= 1.6
            effect('step', seat)
          end
        end
        if blocked && @bump_cooldowns[seat].zero?
          @bump_cooldowns[seat] = 0.4
          effect(boundary ? 'boundary' : 'bump', seat)
        end
        track_position(seat, old_x, old_y, dt)
        if seat == aim_seat
          # Observe the same geometry as this player's shot, before later seats
          # move. Keep only this step's latest acquisition, never network state.
          target = self.class.target_in_aim(@players, seat, map: @map, range: weapon(seat).range, doors: @doors, teams: @teams)
          @frame_aim_target = target if target
        end
        fire_input(seat, input[:fire] == true, dt)
      end
      advance_arrows(dt)
      update_presents(dt)
      self
    end

    private :advance_frame

    def aim(seat, degrees)
      return false unless seat.is_a?(Integer) && seat.between?(0, @players.length - 1)
      player = @players[seat]
      return false if player.health <= 0 || @needs_release[seat]
      return false unless degrees.is_a?(Numeric) && degrees.real? && degrees.finite? && degrees.between?(-360, 360)
      player.angle = (player.angle + degrees) % 360.0
      true
    end

    def command(seat, name, aim_offset: 0.0)
      return false unless seat.is_a?(Integer) && seat >= 0 && seat < @players.length
      player = @players[seat]
      return false unless player && player.health > 0 && !@needs_release[seat]
      case name
      when 'ability_left', 'ability_right'
        return begin_ability(seat, name)
      when 'jump'
        return false unless player.jump_left.zero? && player.jump_cooldown.zero?
        player.jump_left = JUMP_TIME
        player.jump_cooldown = JUMP_TIME + JUMP_RECOVERY
        combat(seat)[:still] = 0.0
        effect('jump', seat)
      when 'fire'
        return false if attack_blocked?(seat)
        busy = @cooldowns[seat] > 0.000000001 || player.reload_left > 0 || player.jump_left > 0
        return false unless aim_offset.is_a?(Numeric) && aim_offset.real? && aim_offset.finite? && aim_offset.between?(-360, 360)
        if weapon(seat).fire_mode == :auto && busy
          return false unless @queued_shots[seat].nil? && player.reload_left.zero? && player.jump_left.zero? && @cooldowns[seat] <= FIRE_TOLERANCE
          @queued_shots[seat] = (player.angle + aim_offset) % 360.0
          return true
        end
        return false if weapon(seat).fire_mode != :auto && !@armed[seat]
        @command_fire[seat] = true if weapon(seat).fire_mode != :auto
        if weapon(seat).fire_mode == :melee
          start_melee(seat) unless busy
        elsif !busy
          fire(seat, aim_offset: aim_offset)
        end
      when 'fire_release'
        @command_fire[seat] = false
        @armed[seat] = true
        @melee_left[seat] = nil
      when 'reload'
        return false unless player.reload_left.zero?
        @inventories[seat].ammo = player.ammo
        return false unless @inventories[seat].start_reload
        @queued_shots[seat] = nil
        player.reload_left = reload_duration(seat)
        effect(weapon_effect('reload', seat), seat)
      when *Weapons::SELECT_COMMANDS.keys
        id = Weapons::SELECT_COMMANDS.fetch(name)
        id = Professions.fetch(@professions[seat])[:slots][id] if @professions
        return false unless @inventories[seat].owned?(id) && id != weapon(seat).id
        draw_weapon(seat) { @inventories[seat].select(id) }
      when 'weapon_next', 'weapon_previous'
        draw_weapon(seat) { @inventories[seat].switch(name == 'weapon_next' ? 1 : -1) }
      when 'turn_left' then player.angle = (player.angle - 90.0) % 360.0
      when 'turn_right' then player.angle = (player.angle + 90.0) % 360.0
      else return false
      end
      true
    end

    WIRE_PRECISION = 2

    def snapshot
      state = {'p' => @players.each_with_index.map do |player, seat|
        # Local aiming/audio must query the same geometry as actual shots.
        # Compact only the transmitted copy, not the host's presentation.
        player.to_a.each_with_index.map { |value, index| value.is_a?(Float) && index > 2 ? value.round(3) : value } +
          [weapon(seat).id, @inventories[seat].clips, @inventories[seat].owned_mask]
      end, 'fx' => (@effects + @ricochets).sort_by { |row| [row[0], row[1] == 'ricochet' ? 1 : 0] }.map(&:dup), 'k' => @kill_sequence}
      state['d'] = @doors.state if @doors && !@doors.definitions.empty?
      state['l'] = @presents.state unless @presents.slots.empty?
      state['c'] = profession_snapshot if @professions
      state['a'] = projectile_snapshot if @professions
      state
    end

    def drain_kills
      result = @kills
      @kills = []
      result
    end

    def weapon(seat); @inventories.fetch(seat).weapon; end

    def width; @map ? @map.width : WIDTH; end
    def height; @map ? @map.height : HEIGHT; end
    def spawns; @map ? @map.spawns : SPAWNS; end
    def bounds; @map&.respond_to?(:bounds) ? @map.bounds : [0.0, 0.0, width, height]; end

    def walkable?(x, y, radius = PLAYER_RADIUS)
      return @map.walkable?(x, y, radius) if @map
      return false unless x >= radius && y >= radius && x <= WIDTH - radius && y <= HEIGHT - radius
      PILLARS.none? do |left, bottom, right, top|
        nearest_x = [[x, left].max, right].min
        nearest_y = [[y, bottom].max, top].min
        Math.hypot(x - nearest_x, y - nearest_y) <= radius
      end
    end

    def line_clear?(x1, y1, x2, y2)
      dx, dy = x2 - x1, y2 - y1
      distance = Math.hypot(dx, dy)
      return true if distance.zero?
      self.class.wall_distance(x1, y1, dx / distance, dy / distance, map: @map, doors: @doors) >= distance
    end

    def self.target_in_aim(players, seat, aim_offset: 0.0, map: nil, range: nil, doors: nil, radar: false, teams: nil, hit_radius: 0.7, retain_jumping_target: nil)
      return unless seat.is_a?(Integer) && seat.between?(0, players.length - 1)
      shooter = players[seat]
      return if shooter[3] <= 0
      range ||= Weapons.fetch(shooter.length > 12 ? shooter[12] : 0).range
      angle = (shooter[2] + aim_offset) * Math::PI / 180.0
      dx, dy = Math.sin(angle), Math.cos(angle)
      candidates = players.each_with_index.filter_map do |player, target|
        next if target == seat || player[3] <= 0 || allies?(teams, seat, target)
        # Only a previously acquired keyboard brake may retain a jumping seat.
        # Shots, exact hit cues and acquiring a new target still exclude it.
        next if player.length > 10 && player[10].to_f > 0 && target != retain_jumping_target
        x, y = player[0] - shooter[0], player[1] - shooter[1]
        along = x * dx + y * dy
        across = (x * dy - y * dx).abs
        next unless along > 0 && across <= hit_radius
        [along - Math.sqrt(hit_radius**2 - across**2), target]
      end
      hit = candidates.min_by(&:first)
      return if !hit || hit[0] > range || hit[0] >= wall_distance(shooter[0], shooter[1], dx, dy, map: map, doors: doors, radar: radar)
      hit[1]
    end

    def self.target_on_radar(players, seat, map: nil, doors: nil, teams: nil, allies: false)
      radar_candidates(players, seat, map: map, doors: doors, teams: teams, allies: allies)
        .select { |_target, _zone, _distance, difference| difference.abs <= 40.000001 }
        .min_by { |_target, _zone, distance, _difference| distance }&.first
    end

    def self.radar_targets(players, seat, map: nil, doors: nil, teams: nil, allies: false)
      radar_candidates(players, seat, map: map, doors: doors, teams: teams, allies: allies)
        .to_h { |target, zone, _distance, _difference| [target, zone] }
    end

    def self.radar_candidates(players, seat, map:, doors:, teams:, allies:)
      return [] unless seat.is_a?(Integer) && seat.between?(0, players.length - 1)
      listener = players[seat]
      return [] if listener[3] <= 0
      players.each_with_index.filter_map do |player, target|
        next if target == seat || player[3] <= 0
        next if allies?(teams, seat, target) != allies
        x, y = player[0] - listener[0], player[1] - listener[1]
        distance = Math.hypot(x, y)
        bearing = Math.atan2(x, y) * 180.0 / Math::PI
        difference = distance.zero? ? 0.0 : (bearing - listener[2] + 180.0) % 360.0 - 180.0
        zone = difference.abs <= 90.000001 ? :front : :back
        next if distance > (zone == :front ? RADAR_RANGE : RADAR_BACK_RANGE)
        unless distance.zero?
          next if distance >= wall_distance(listener[0], listener[1], x / distance, y / distance,
            map: map, doors: doors, radar: true)
        end
        [target, zone, distance, difference]
      end
    end
    private_class_method :radar_candidates

    private

    def advance_player_state(seat, dt, inactive)
      return if @active && !@active[seat] || @professions && @professions[seat].nil?
      player = @players[seat]
      advance_profession(seat, dt)
      advance_weapons(seat, dt)
      @bump_cooldowns[seat] = countdown(@bump_cooldowns[seat], dt)
      if inactive
        player.respawn_left = countdown(player.respawn_left, dt)
        respawn(seat) if player.respawn_left.zero? && (!@death_limits || remaining_lives(seat) > 0)
      else
        player.jump_cooldown = countdown(player.jump_cooldown, dt)
        if player.jump_left > 0
          player.jump_left = countdown(player.jump_left, dt)
          effect('land', seat) if player.jump_left.zero?
        end
        player.shield_left = countdown(player.shield_left, dt)
      end
    end

    def effect(kind, seat, target = nil, x: nil, y: nil)
      player = @players[seat]
      @effect_sequence += 1 unless kind == 'ricochet'
      pool = kind == 'ricochet' ? @ricochets : @effects
      pool << [@effect_sequence, kind.freeze, seat, (x || player.x).round(3), (y || player.y).round(3), target]
      @effects.shift while @effects.length > 12
      @ricochets.shift while @ricochets.first && @ricochets.first[0] < @effects.first[0]
    end

    def countdown(value, dt)
      remaining = value - dt
      remaining <= 0.000000001 ? 0.0 : remaining
    end

    def cooldown_countdown(value, dt)
      remaining = value - dt
      return 0.0 if remaining.abs <= 0.000000001
      [remaining, -FIRE_TOLERANCE].max
    end

    def respawn(seat)
      @damage_credit.new_life(seat)
      player = @players[seat]
      @match_log&.respawn(seat)
      @damage_sources[seat].clear
      opponents = @players.each_with_index.select { |other, index| index != seat && other.health > 0 && !ally?(seat, index) }.map(&:first)
      player.x, player.y = spawns.max_by do |x, y|
        opponents.map { |other| Math.hypot(x - other.x, y - other.y) }.min || 0.0
      end
      player.angle = Math.atan2(width / 2 - player.x, height / 2 - player.y) * 180.0 / Math::PI % 360.0
      @inventories[seat] = Inventory.new(@professions&.[](seat))
      @inventories[seat].switch(1) if player.deaths > 0 && !@professions
      @combat[seat] = fresh_combat if @combat
      @reloads[seat].fill(0.0)
      @weapon_cooldowns[seat].fill(0.0)
      player.health, player.ammo = max_health(seat), @inventories[seat].ammo
      player.reload_left, player.respawn_left, player.shield_left = 0.0, 0.0, 1.5
      player.jump_left, player.jump_cooldown = 0.0, 0.0
      @cooldowns[seat] = 0.0
      @command_fire[seat], @armed[seat], @melee_left[seat], @queued_shots[seat] = false, true, nil, nil
      @step_distances[seat] = 0.0
      @bump_cooldowns[seat] = 0.0
      effect('spawn', seat)
    end

    def self.wall_distance(x, y, dx, dy, map: nil, doors: nil, radar: false)
      if map
        distance = map.wall_distance(x, y, dx, dy)
        return doors ? [distance, doors.ray_distance(x, y, dx, dy, include_open: !radar)].min : distance
      end
      distances = []
      distances << (WIDTH - x) / dx if dx > 0.000000001
      distances << -x / dx if dx < -0.000000001
      distances << (HEIGHT - y) / dy if dy > 0.000000001
      distances << -y / dy if dy < -0.000000001
      PILLARS.each do |left, bottom, right, top|
        near, far = 0.0, Float::INFINITY
        [[x, dx, left, right], [y, dy, bottom, top]].each do |origin, direction, low, high|
          if direction.abs < 0.000000001
            far = -1.0 if origin < low || origin > high
          else
            first, last = [(low - origin) / direction, (high - origin) / direction].sort
            near = [near, first].max
            far = [far, last].min
          end
        end
        distances << near if near <= far
      end
      distances.min || 0.0
    end

    def fire(seat, aim_offset: 0.0)
      shooter = @players[seat]
      return if shooter.health <= 0 || shooter.reload_left > 0 || shooter.jump_left > 0 || @needs_release[seat]
      return if attack_blocked?(seat)
      late = weapon(seat).fire_mode == :auto && @cooldowns[seat].between?(-MAX_SUBSTEP, 0.0) ? -@cooldowns[seat] : 0.0
      @cooldowns[seat] = weapon(seat).fire_interval - late
      if shooter.ammo <= 0 && weapon(seat).fire_mode != :melee
        effect(weapon_effect('empty', seat), seat)
        return
      end
      shooter.ammo -= 1 unless weapon(seat).fire_mode == :melee
      @inventories[seat].ammo = shooter.ammo
      return launch_arrow(seat, aim_offset) if weapon(seat).id == 13
      target = self.class.target_in_aim(@players, seat, aim_offset: aim_offset, map: @map, range: weapon(seat).range, doors: @doors, teams: @teams)
      effect(weapon_effect('shot', seat), seat, target) unless weapon(seat).fire_mode == :melee
      @armed[seat] = false if weapon(seat).fire_mode != :auto
      ricochet(seat, aim_offset) unless target
      return unless target
      victim = @players[target]
      return if victim.shield_left > 0
      amount = weapon(seat).damage
      amount = (amount * profession_data(seat).fetch(:melee, 1.0)).ceil if weapon(seat).fire_mode == :melee
      damage(seat, target, amount, hit: weapon(seat).id == 16 ? 'knife_hit' : 'hit')

    end

    def kill(seat, target)
      shooter, victim = @players.values_at(seat, target)
      effect('death', target, seat)
      victim.respawn_left = RESPAWN_TIME
      victim.reload_left = 0.0
      victim.jump_left, victim.jump_cooldown = 0.0, 0.0
      @command_fire[target], @armed[target], @melee_left[target], @queued_shots[target] = false, true, nil, nil
      dropped = @presents.drop(victim.x, victim.y, weapon(target).id)
      if dropped
        item = @presents.slots[dropped]
        effect('loot_spawn', target, dropped, x: item.x, y: item.y)
      end
      victim.deaths += 1
      shooter.kills += 1
      @needs_release[target] = true
      @combat[target] = fresh_combat if @combat
      kill_bonus(seat)
      @kill_sequence += 1
      record = {id: @kill_sequence, killer: seat, victim: target}
      assists = @damage_credit.assistants(target, seat, @elapsed_time, profession_data(target)[:health],
        eligible: ->(other) { (!@active || @active[other]) && !ally?(other, target) })
      record[:assists] = assists unless assists.empty?
      @kills << record
    end

    def ricochet(seat, aim_offset)
      definition = weapon(seat)
      return if definition.fire_mode == :melee || [13, 16].include?(definition.id)
      shooter = @players[seat]
      angle = (shooter.angle + aim_offset) * Math::PI / 180.0
      dx, dy = Math.sin(angle), Math.cos(angle)
      distance = self.class.wall_distance(shooter.x, shooter.y, dx, dy, map: @map, doors: @doors)
      return unless distance.finite? && distance.between?(0.0, definition.range)
      seed = @ricochet_seed ^ ((@effect_sequence << 8) | (seat << 4) | definition.id)
      variant = Random.new(seed).rand(1..10)
      effect('ricochet', seat, variant, x: ricochet_coordinate(shooter.x, dx, distance),
        y: ricochet_coordinate(shooter.y, dy, distance))
    end

    def ricochet_coordinate(origin, direction, distance)
      point = origin + direction * [distance - 0.01, 0.0].max
      return point if direction.abs < 0.000000001
      (direction > 0 ? (point * 100).floor : (point * 100).ceil) / 100.0
    end

    def advance_weapons(seat, dt)
      player, inventory = @players[seat], @inventories[seat]
      active = inventory.active_id
      @reloads[seat][active] = player.reload_left
      @weapon_cooldowns[seat][active] = @cooldowns[seat]
      Weapons::DATA.each_index do |id|
        previous = @weapon_cooldowns[seat][id]
        @weapon_cooldowns[seat][id] = cooldown_countdown(@weapon_cooldowns[seat][id], dt)
        bow_ready(seat, selected: false) if id == 13 && previous > 0 && @weapon_cooldowns[seat][id] <= 0
        next unless @reloads[seat][id] > 0
        @reloads[seat][id] = countdown(@reloads[seat][id], dt)
        if @reloads[seat][id].zero?
          inventory.finish_reload(id)
          player.ammo = inventory.ammo if id == active
        end
      end
      @cooldowns[seat] = @weapon_cooldowns[seat][active]
      player.reload_left = @reloads[seat][active]
    end

    def draw_weapon(seat)
      player, inventory = @players[seat], @inventories[seat]
      @reloads[seat][inventory.active_id] = player.reload_left
      @weapon_cooldowns[seat][inventory.active_id] = @cooldowns[seat]
      inventory.ammo = player.ammo
      yield
      player.ammo = inventory.ammo
      player.reload_left = @reloads[seat][inventory.active_id]
      @cooldowns[seat] = @weapon_cooldowns[seat][inventory.active_id]
      @command_fire[seat], @armed[seat], @melee_left[seat], @queued_shots[seat] = false, true, nil, nil
      effect('weapon_draw', seat, inventory.active_id)
      bow_ready(seat) if @cooldowns[seat] <= 0
    end

    def start_melee(seat)
      return if @melee_left[seat]
      @melee_left[seat] = MELEE_WINDUP
      effect("swing_#{weapon(seat).id}", seat)
    end

    def fire_input(seat, held, dt)
      return if attack_blocked?(seat)
      if @queued_shots[seat] && @cooldowns[seat] <= 0.000000001
        angle, @queued_shots[seat] = @queued_shots[seat], nil
        offset = (angle - @players[seat].angle + 180.0) % 360.0 - 180.0
        fire(seat, aim_offset: offset) if weapon(seat).fire_mode == :auto
        return unless held
      end
      unless held || @command_fire[seat]
        @armed[seat], @melee_left[seat] = true, nil
        return
      end
      player = @players[seat]
      if player.jump_left > 0 || player.reload_left > 0
        @melee_left[seat] = nil
        return
      end
      if weapon(seat).fire_mode == :melee
        if @melee_left[seat]
          @melee_left[seat] = countdown(@melee_left[seat], dt)
          if @melee_left[seat].zero?
            @melee_left[seat] = nil
            fire(seat)
          end
        elsif @armed[seat] && @cooldowns[seat] <= 0.000000001
          start_melee(seat)
        end
      elsif @cooldowns[seat] <= 0.000000001 && (weapon(seat).fire_mode == :auto || @armed[seat])
        fire(seat)
      end
    end

    def door_effect(kind, seat, index)
      door = @doors.definitions.fetch(index)
      effect(kind, seat, index, x: door[:x], y: door[:y])
    end

    def weapon_effect(kind, seat)
      weapon(seat).id.zero? ? kind : "#{kind}_#{weapon(seat).id}"
    end

    def update_presents(dt)
      @presents.advance(dt).each do |index|
        item = @presents.slots[index]
        effect('loot_spawn', 0, index, x: item.x, y: item.y)
      end
      @presents.collect(@players).each do |index, seat, kind, weapon_id|
        item = @presents.slots[index]
        if kind == 1
          @players[seat].health += profession_data(seat)[:medkit]
          clear_poison(seat, 'poison_cure') if profession_data(seat)[:cure]
          effect('health_take', seat, x: item.x, y: item.y)
        else
          result = @inventories[seat].pickup(weapon_id)
          @players[seat].ammo = @inventories[seat].ammo
          effect(result == :ammo ? 'ammo_take' : 'weapon_take', seat, weapon_id, x: item.x, y: item.y)
        end
      end
    end

    def bounded(value, minimum, maximum)
      number = Float(value)
      number = 0.0 unless number.finite?
      [[number, minimum].max, maximum].min
    rescue ArgumentError, TypeError
      [[0.0, minimum].max, maximum].min
    end

    def axis(value)
      bounded(value, -1.0, 1.0)
    end
  end
end
