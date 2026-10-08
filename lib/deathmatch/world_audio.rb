require_relative 'doors'
require_relative 'presents'

module GameRoomDeathmatch
  module WorldAudio
    MAX_WORLD_EFFECT_VOICES = 16
    MAX_DOOR_VOICES = 12
    DOOR_GAIN = 0.7
    DOOR_ROLLOFF = 0.45
    DOOR_ECHO_RANGE = 12.0
    DOOR_ECHO_CELL = 0.35
    DOOR_ECHO_WET = 0.35
    DOOR_VARIETY_MAPS = %w[rtr_clocktower rtr_clocktower_wider].freeze
    DOOR_VARIANTS = %w[default adoor rdoor hdoor sdoor jbdoor1].freeze
    MAX_PRESENT_VOICES = 8
    # Port clock: 21 original updates at an assumed 16 ms per update.
    PRESENT_INTERVAL = 21 * 0.016
    WORLD_RADIUS = 40.0
    DOOR_LABELS = %w[default adoor hdoor jbdoor1 rdoor sdoor].freeze
    DOOR_ASSETS = DOOR_LABELS.flat_map { |label| %w[open close loop].map { |role| "rtr_door_#{label}_#{role}" } }.freeze

    PRESENT_ASSETS = %w[rtr_present_health_loop rtr_present_health_take rtr_present_weapon_loop
      rtr_present_weapon_take rtr_present_spawn].freeze
    RICOCHET_ASSETS = (1..10).map { |index| "rtr_rico_#{index}".freeze }.freeze
    WORLD_EFFECTS = %w[door_open door_close health_take weapon_take ammo_take loot_spawn ricochet].freeze
    GUN_IDS = ((0..12).to_a - [4, 9]).freeze
    WEAPON_ASSETS = (GUN_IDS.reject(&:zero?).flat_map do |id|
      %w[fire reload empty].map { |role| "rtr_weapon_#{id}_#{role}" }
    end + (GUN_IDS + [9]).map { |id| "rtr_weapon_#{id}_draw" } +
      [4, 9].flat_map { |id| ['', '2', '3'].map { |suffix| "rtr_weapon_#{id}_fire#{suffix}" } }).freeze

    private

    def weapon_effect_asset(kind, target, number)
      if kind == 'weapon_draw'
        return 'rtr_weapon_9_draw' if target.is_a?(Integer) && target.between?(13, 16)
        return "rtr_weapon_#{target}_draw" if (GUN_IDS + [9]).include?(target)
      elsif (match = /\A(shot|reload|empty|swing)_([0-9]+)\z/.match(kind))
        role, id = match[1], match[2].to_i
        return unless id.to_s == match[2]
        if role == 'swing'
          return unless [4, 9].include?(id)
          variant = number % 3 + 1
          return "rtr_weapon_#{id}_fire#{variant == 1 ? '' : variant}"
        end
        return unless GUN_IDS.include?(id) && id != 0
        "rtr_weapon_#{id}_#{role == 'shot' ? 'fire' : role}"
      end
    end

    def clear_world
      @world_active = false
      clear_presents
      @present_entries = []
      @present_state = @present_profession = @present_selection = nil
      @door_sounds.each_value { |sound, _frequency| release_sound(sound) }
      @door_sounds.clear
      @world_effect_voices.each_value do |key|
        release_sound(@sounds.delete(key))
        @sources.delete(key)
        @frequencies.delete(key)
      end
      @world_effect_voices.clear
    end

    def clear_presents
      @present_sounds.each_value { |sound, _frequency, _entry, _due| release_sound(sound) }
      @present_sounds.clear
    end

    def update_presents(snapshot)
      state = snapshot['l']
      profession = listener_profession
      return if state.is_a?(String) && @map && state == @present_state && profession == @present_profession
      @present_entries = []
      @present_state = @present_selection = nil
      return unless snapshot.key?('l') && @map
      @present_entries = Presents.decode(state, @map).map do |entry|
        next unless entry
        x, y, kind, weapon = entry
        next if kind == 2 && profession && !Professions.allowed?(profession, weapon)
        [kind == 1 ? 'rtr_present_health_loop' : 'rtr_present_weapon_loop', x, y, weapon]
      end
      @present_state, @present_profession = state.dup.freeze, profession&.dup&.freeze
    rescue ArgumentError
      @present_entries = []
      @present_state = @present_selection = nil
    end

    def mix_presents
      player = @viewer.is_a?(Integer) && @viewer >= 0 ? @snapshot['p'][@viewer] : nil
      return clear_presents unless @world_active && player && player[3] > 0
      nearest = nearest_presents(player)
      @present_sounds.keys.each do |index|
        if !nearest.include?(index) || @present_sounds[index][2] != @present_entries[index]
          release_sound(@present_sounds.delete(index).first)
        end
      end
      now = @clock.call
      nearest.each do |index|
        entry = @present_entries[index]
        asset, x, y = entry
        unless @present_sounds.key?(index)
          sound = create_voice(asset, loop: false)
          @present_sounds[index] = [sound, sound&.frequency, entry, now + PRESENT_INTERVAL]
        end
        sound, frequency, _entry, due = @present_sounds[index]
        next unless sound
        position_sound(sound, asset, frequency, x, y, false, 'present', restart: now + 1e-12 >= due)
        sound.pause unless sound.volume > 0
        next if now + 1e-12 < due
        @present_sounds[index][3] = now + PRESENT_INTERVAL
        next unless sound.volume > 0
        restart(sound)
      end
    end

    def nearest_presents(player)
      x, y = player
      if @present_selection && @present_selection[0] == x && @present_selection[1] == y
        return @present_selection[2]
      end
      nearest = nearest_world(@present_entries, MAX_PRESENT_VOICES)
      @present_selection = [x, y, nearest]
      nearest
    end

    def nearest_world(entries, limit)
      listener = @snapshot['p'][@viewer || 0]
      return [] unless listener
      entries.each_index.select { |index| entries[index] }.min_by(limit) do |index|
        entry = entries[index]
        Math.hypot(entry[1] - listener[0], entry[2] - listener[1])
      end.select do |index|
        entry = entries[index]
        Math.hypot(entry[1] - listener[0], entry[2] - listener[1]) <= WORLD_RADIUS
      end
    end

    def mix_doors
      return unless @world_active
      nearest = audible_doors
      (@door_sounds.keys - nearest).each { |index| release_sound(@door_sounds.delete(index).first) }
      nearest.each do |index|
        asset, x, y = @door_entries[index]
        unless @door_sounds.key?(index)
          sound = create_voice(asset, loop: true)
          @door_sounds[index] = [sound, sound&.frequency, attach_door_echo(sound)]
        end
        sound, frequency, echo = @door_sounds[index]
        next unless sound
        position_sound(sound, asset, frequency, x, y, false, 'door')
        tune_door_echo(echo, x, y)
        if sound.volume > 0
          restart(sound) unless sound.playing?
        else
          sound.pause
        end
      end
    end

    def audible_doors
      listener = @snapshot['p'][@viewer || 0]
      return [] unless listener
      distance = ->(entry) { Math.hypot(entry[1] - listener[0], entry[2] - listener[1]) }
      @door_entries.each_index.select { |index| @door_entries[index] && distance.(@door_entries[index]) <= WORLD_RADIUS }
        .min_by(MAX_DOOR_VOICES) do |index|
          entry = @door_entries[index]
          [occlusion_units(listener, entry[1], entry[2]) > 0 ? 1 : 0, distance.(entry)]
        end
    end

    def door_echo?
      @echo_settings ||= echo_preferences
      @echo_settings[0] && defined?(::BassFXEffect) && defined?(::EchoEffect) && ::EchoEffect <= ::BassFXEffect &&
        ::BassFXEffect.available?
    rescue StandardError
      false
    end

    def attach_door_echo(sound)
      return unless sound && door_echo? && sound.respond_to?(:effect_add)
      effect = ::EchoEffect.new(dry_mix: 1.0, wet_mix: 0.0, feedback: 0.0, delay: 0.01, stereo: false, enabled: false)
      sound.effect_add(effect)
      [effect, nil]
    rescue StandardError
      nil
    end

    def door_echo_target(x, y)
      listener = @snapshot['p'][@viewer || 0]
      return unless listener
      distance = Math.hypot(x - listener[0], y - listener[1])
      closeness = [1.0 - distance / DOOR_ECHO_RANGE, 0.0].max
      wet = (DOOR_ECHO_WET * 10**(@echo_settings[1] / 20.0) * closeness).clamp(0.0, 1.0)
      delay = 2.0 * [distance, 0.5].max * DOOR_ECHO_CELL / EchoGeometry::SOUND_SPEED
      [(delay * 10_000).round / 10_000.0, (wet * 50).round / 50.0]
    end

    def tune_door_echo(entry, x, y)
      return unless entry && entry[0]
      target = door_echo_target(x, y)
      return if target.nil? || entry[1] == target
      effect = entry[0]
      effect.delay, effect.wet_mix = target
      effect.enabled = target[1] > 0
      entry[1] = target
    rescue StandardError
      entry[0] = nil
    end

    def door_labels(map, doors)
      definitions = Array(doors&.definitions)
      labels = definitions.map { |door| DOOR_LABELS.include?(door[:label]) ? door[:label] : 'default' }
      return labels unless map.respond_to?(:id) && DOOR_VARIETY_MAPS.include?(map.id)
      seen = Array.new(definitions.length, false)
      groups = definitions.each_index.filter_map do |start|
        next if seen[start] || labels[start] != 'default'
        seen[start] = true
        queue, group = [start], []
        until queue.empty?
          index = queue.shift
          group << index
          definitions.each_index do |other|
            next if seen[other] || labels[other] != 'default'
            next unless (definitions[other][:x] - definitions[index][:x]).abs + (definitions[other][:y] - definitions[index][:y]).abs == 1
            seen[other] = true
            queue << other
          end
        end
        group
      end
      groups.sort_by { |group| group.map { |index| [definitions[index][:y], definitions[index][:x]] }.min }.each_with_index do |group, number|
        group.each { |index| labels[index] = DOOR_VARIANTS[number % DOOR_VARIANTS.length] }
      end
      labels
    end

    def world_effect_key(asset, number)
      slot = number % MAX_WORLD_EFFECT_VOICES
      key = [[:world, slot], asset]
      retire_variant(@world_effect_voices, slot, key)
      key
    end

    def retire_weapon_voice(key, kind)
      role = kind == 'weapon_draw' ? 'draw' : kind.split('_').first
      role = 'shot' if role == 'swing'
      return unless %w[shot reload empty draw].include?(role)
      retire_variant(@weapon_voices, [key[0], role], key)
    end

    def retire_variant(pool, slot, key)
      previous = pool[slot]
      if previous && previous != key
        release_sound(@sounds.delete(previous))
        @frequencies.delete(previous)
        @sources.delete(previous)
      end
      pool[slot] = key
    end

    def door_asset(index, role)
      return unless index.is_a?(Integer) && index >= 0
      door = @doors&.definitions&.[](index)
      return unless door
      label = @door_labels&.[](index) || (DOOR_LABELS.include?(door[:label]) ? door[:label] : 'default')
      "rtr_door_#{label}_#{role}"
    end

    def world_effect_asset(kind, target)
      case kind
      when 'ricochet'
        RICOCHET_ASSETS[target - 1] if target.is_a?(Integer) && target.between?(1, 10)
      when 'door_open' then door_asset(target, 'open')
      when 'door_close' then door_asset(target, 'close')
      when 'health_take' then 'rtr_present_health_take'
      when 'weapon_take', 'ammo_take' then 'rtr_present_weapon_take'
      when 'loot_spawn' then 'rtr_present_spawn'
      end
    end
  end
end
