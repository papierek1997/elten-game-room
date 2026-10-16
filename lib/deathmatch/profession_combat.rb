require_relative 'combat_state'

module GameRoomDeathmatch
  module ProfessionCombat
    attr_reader :professions

    def configure_professions(professions, entries: Array.new(professions.length, 0))
      @combat ||= Array.new(@players.length) { fresh_combat }
      @combat << fresh_combat while @combat.length < @players.length
      initial = @professions.nil?
      @professions ||= []
      @profession_entries ||= []
      professions.each_with_index do |profession, seat|
        next if @professions[seat] == profession && @profession_entries[seat] == entries[seat]
        same_profession = seat < @professions.length && @professions[seat] == profession && !initial
        @professions[seat], @profession_entries[seat] = profession, entries[seat]
        next if same_profession
        if initial && profession == 'soldier'
          @inventories[seat] = Inventory.new(profession)
        else
          respawn(seat)
        end
        @players[seat].health = 0 unless profession
      end
      @presents.professions = @professions
      @effects.reject! { |event| @professions[event[2]].nil? && self.class.character_effect?(event) }
    end

    def ability_error(seat, name)
      definition = profession_data(seat)
      return :unavailable unless definition[:dash_cooldown] && (name == 'ability_left' || @professions[seat] == 'partisan')
      return :weapon if @professions[seat] == 'berserker' && weapon(seat).fire_mode != :melee
      return :cooldown if combat(seat)[:cooldown] > 0
      return :jump if @players[seat].jump_left > 0
      nil
    end

    private

    def fresh_combat
      {cooldown: 0.0, dash: 0.0, rage: 0.0, still: 0.0, moving: false, poison: nil, armor: 0.0, stun: 0.0, stunned: false}
    end

    def combat(seat)
      @combat ||= []
      @combat[seat] ||= fresh_combat
    end

    def profession_data(seat)
      Professions.fetch(@professions&.[](seat))
    end

    def profession_speed(seat)
      data = profession_data(seat)
      data[:speed] * (combat(seat)[:rage] > 0 ? data.fetch(:rage_speed, 1.0) : 1.0)
    end

    def profession_snapshot
      CombatState.encode(@players.each_index.map do |seat|
        data = combat(seat)
        poison = data[:poison]
        [@professions ? (Professions::IDS.index(@professions[seat]) || -1) + 1 : 1,
          (data[:cooldown] * 100).ceil, (data[:dash] * 100).ceil, (data[:rage] * 100).ceil,
          (data[:still] * 100).floor, poison ? poison[:source] + 1 : 0,
          poison ? (poison[:left] * 100).ceil : 0, poison ? (poison[:tick] * 100).ceil : 0]
      end)
    end

    def advance_profession(seat, dt)
      data = combat(seat)
      data[:cooldown] = countdown(data[:cooldown], dt)
      data[:rage] = countdown(data[:rage], dt)
      data[:armor] = countdown(data[:armor].to_f, dt) unless data[:dash] > 0
      data[:stun] = countdown(data[:stun].to_f, dt)
      return unless @players[seat].health > 0
      poison = data[:poison]
      return unless poison
      if @profession_entries && @profession_entries[poison[:source]] != poison[:entry] || @active && !@active[poison[:source]]
        clear_poison(seat, 'poison_end')
        return
      end
      elapsed = [dt, poison[:left]].min
      poison[:left] = countdown(poison[:left], elapsed)
      poison[:tick] -= elapsed
      # Keep the fraction past each tick. Resetting to a full interval made
      # the fifth tick slip beyond expiry with ordinary irregular frames.
      while poison[:tick] <= 1e-9 && combat(seat)[:poison].equal?(poison) && @players[seat].health > 0
        effect('poison_tick', seat, poison[:source])
        poison[:tick] += Professions.fetch('partisan')[:poison_interval]
        damage(poison[:source], seat, Professions.fetch('partisan')[:poison_damage], damage_weapon: 13)
      end
      clear_poison(seat, 'poison_expired') if poison[:left].zero? && @players[seat].health > 0 && combat(seat)[:poison]
    end

    def apply_poison(source, seat)
      return unless @players[seat].health > 0
      definition = Professions.fetch('partisan')
      combat(seat)[:poison] = {source: source, entry: @profession_entries&.[](source),
        left: definition[:poison_duration], tick: definition[:poison_interval]}
      effect('poison_apply', seat, source)
    end

    def clear_poison(seat, kind)
      return unless combat(seat)[:poison]
      source = combat(seat)[:poison][:source]
      combat(seat)[:poison] = nil
      effect(kind, seat, source)
    end

    def begin_ability(seat, name)
      return false if ability_error(seat, name)
      data, definition = combat(seat), profession_data(seat)
      angle = @players[seat].angle
      angle += name == 'ability_left' ? -90 : 90 if @professions[seat] == 'partisan'
      radians = angle * Math::PI / 180
      data[:direction] = [Math.sin(radians), Math.cos(radians)]
      data[:dash], data[:cooldown] = definition.values_at(:dash_time, :dash_cooldown)
      data[:still] = 0.0
      if definition[:charge_armor]
        data[:armor] = definition[:charge_armor_after]
        data[:stunned] = false
      end
      @melee_left[seat] = @queued_shots[seat] = nil
      @command_fire[seat] = false
      effect(@professions[seat] == 'berserker' ? 'charge' : 'dodge', seat)
      true
    end

    def move_dash(seat, dt)
      data, definition, player = combat(seat), profession_data(seat), @players[seat]
      distance = definition[:dash_distance] * [dt, data[:dash]].min / definition[:dash_time]
      dx, dy = data[:direction].map { |value| value * distance }
      steps = [(distance / 0.1).ceil, 1].max
      steps.times do
        x, y = player.x + dx / steps, player.y + dy / steps
        unless walkable?(x, y) && line_clear?(player.x, player.y, x, y)
          data[:dash] = 0.0
          break
        end
        player.x, player.y = x, y
      end
      data[:dash] = countdown(data[:dash], dt)
      charge_stun(seat) if definition[:charge_stun] && !data[:stunned]
      effect('land', seat) if data[:dash].zero? && @professions[seat] == 'partisan'
      data[:moving] = true
      data[:still] = 0.0
    end

    def charge_stun(seat)
      definition, player = profession_data(seat), @players[seat]
      reach = definition[:charge_stun_reach]
      target = @players.each_index.select do |other|
        victim = @players[other]
        other != seat && victim.health > 0 && victim.jump_left.zero? && !ally?(seat, other) &&
          Math.hypot(victim.x - player.x, victim.y - player.y) <= reach && line_clear?(player.x, player.y, victim.x, victim.y)
      end.min_by { |other| Math.hypot(@players[other].x - player.x, @players[other].y - player.y) }
      return unless target
      combat(seat)[:stunned] = true
      combat(target)[:stun] = definition[:charge_stun]
      @melee_left[target] = @queued_shots[target] = nil
      @command_fire[target] = false
      effect('stun', target, seat)
    end

    def stunned?(seat)
      combat(seat)[:stun].to_f > 0
    end

    def advance_dash(seat, dt)
      return false unless combat(seat)[:dash] > 0
      move_dash(seat, dt)
      true
    end

    def track_position(seat, x, y, dt)
      data, player, definition = combat(seat), @players[seat], profession_data(seat)
      data[:moving] = player.x != x || player.y != y
      if data[:moving] || player.jump_left > 0
        data[:still] = 0.0
      elsif definition[:entrench]
        previous = data[:still]
        data[:still] = [previous + dt, definition[:entrench]].min
        data[:still] = definition[:entrench] if data[:still] + 1e-9 >= definition[:entrench]
        effect('entrench', seat) if previous < definition[:entrench] && data[:still] >= definition[:entrench]
      end
    end

    def attack_blocked?(seat)
      combat(seat)[:dash] > 0 || stunned?(seat) || weapon(seat).id == 15 && combat(seat)[:moving]
    end

    def reload_duration(seat)
      definition = profession_data(seat)
      multiplier = definition.fetch(:reload, []).find { |health, _| @players[seat].health < health }&.last || 1.0
      weapon(seat).reload_time * multiplier
    end

    def damage(source, seat, amount, hit: 'hit', damage_weapon: nil)
      victim = @players[seat]
      return if victim.health <= 0 || victim.shield_left > 0
      definition = profession_data(seat)
      reduced = definition[:resistance_below] && victim.health < definition[:resistance_below] ||
        definition[:entrench] && combat(seat)[:still] >= definition[:entrench]
      amount = (amount * definition[:resistance]).ceil if reduced
      amount = (amount * definition[:charge_armor]).ceil if definition[:charge_armor] && (combat(seat)[:dash] > 0 || combat(seat)[:armor].to_f > 0)
      health_before = victim.health
      victim.health = [victim.health - amount, 0].max
      if source.is_a?(Integer) && source.between?(0, @players.length - 1) && source != seat
        @damage_sources[seat][source] = @elapsed_time
        @damage_credit.record(source, seat, health_before - victim.health, @elapsed_time)
        @activity_credit&.combat(source, seat, health_before - victim.health)
      end
      effect(hit, seat, source)
      @match_log&.damage(self, source, seat, health_before - victim.health, health_before, damage_weapon)
      kill(source, seat) if victim.health.zero?
    end

    def kill_bonus(seat)
      definition, player = profession_data(seat), @players[seat]
      return unless definition[:kill_heal] && player.health > 0
      player.health += definition[:kill_heal].find { |limit, _| player.health < limit }&.last || definition[:kill_heal_rest]
      combat(seat)[:rage] = definition[:rage]
      effect('rage', seat)
    end
  end
end
