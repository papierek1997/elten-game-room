require_relative 'combat_state'

module GameRoomDeathmatch
  module ProfessionAudio
    HEARTBEAT_GAIN = 1.1

    def professions=(values)
      @professions = values&.dup&.freeze
    end

    private

    def profession_at(seat)
      return unless seat.is_a?(Integer)
      return @professions[seat] if @professions
      index = CombatState.decode(@snapshot['c'], @snapshot['p'].length).dig(seat, 0) if @snapshot&.key?('c')
      index && index > 0 ? Professions::IDS[index - 1] : nil
    end

    def listener_profession
      profession_at(@viewer)
    end

    def profession_effect_asset(kind)
      id = {'shot_13' => :bow_shot, 'shot_14' => :revolver_shot, 'reload_14' => :revolver_reload,
        'shot_15' => :sniper_shot, 'reload_15' => :sniper_reload, 'shot_16' => :throwing_knife_throw,
        'knife_hit' => :throwing_knife_hit, 'charge' => :charge_stomp, 'rage' => :berserker_roar, 'dodge' => :dodge,
        'poison_tick' => :poison_tick, 'poison_expired' => :poison_expired, 'bow_ready' => :bow_ready,
        'entrench' => :entrench, 'stun' => :stun}[kind]
      return Professions::SOUNDS.fetch(id) if id
      return 'rtr_weapon_9_draw' if kind == 'reload_16'
      return Professions::SOUNDS[:empty_click] if %w[empty_13 empty_14 empty_15 empty_16].include?(kind)
    end

    def audible_profession_effect?(kind, seat, target)
      return target == @viewer && listener_profession == 'partisan' if kind == 'poison_tick'
      return seat == @viewer || target == @viewer && listener_profession == 'partisan' if kind == 'poison_expired'
      return seat == @viewer && listener_profession == 'partisan' if kind == 'bow_ready'
      if %w[weapon_take ammo_take].include?(kind) && listener_profession
        return Professions.allowed?(listener_profession, target)
      end
      if kind == 'loot_spawn' && listener_profession && @snapshot.key?('l')
        item = Presents.decode(@snapshot['l'], @map)[target]
        return false if item && item[2] == 2 && !Professions.allowed?(listener_profession, item[3])
      end
      return false if %w[poison_apply poison_cure poison_end shot_13].include?(kind)
      true
    end

    def update_heartbeat(paused)
      @heartbeat_paused = paused
      tick_heartbeat
    end

    def tick_heartbeat
      player = @viewer && @snapshot&.dig('p', @viewer)
      active = @heartbeat_paused == false && listener_profession == 'berserker' && player &&
        player[3] > 0 && player[3] < Professions.fetch('berserker')[:resistance_below]
      return stop_heartbeat unless active
      asset = Professions::SOUNDS.fetch(:heartbeat_beat)
      volume = (gain(asset) * HEARTBEAT_GAIN).clamp(0.0, HEARTBEAT_GAIN)
      @heartbeat_voices.to_a.each { |sound| set_volume(sound, volume) }
      return stop_heartbeat if volume <= 0
      now = @clock.call
      return if @heartbeat_at && now < @heartbeat_at
      sound = heartbeat_voice(asset)
      return unless sound
      set_volume(sound, volume, restart: true)
      sound.pan = 0.0
      restart(sound)
      @heartbeat_at = now + 0.33 + (player[3] - 1) * (0.85 - 0.33) / 48.0
    end

    def heartbeat_voice(asset)
      @heartbeat_voices ||= []
      available = @heartbeat_voices.find { |sound| !sound.playing? }
      return available if available
      if @heartbeat_voices.length < 2
        sound = create_voice(asset, loop: false, own: true)
        @heartbeat_voices << sound if sound
        return sound
      end
      @heartbeat_voices.rotate!.last
    end

    def stop_heartbeat
      @heartbeat_voices.to_a.each(&:pause)
      @heartbeat_at = nil
    end

    def close_heartbeat
      @heartbeat_voices.to_a.each { |sound| release_sound(sound) }
      @heartbeat_voices = []
    end

    def step_range(seat)
      Professions.fetch(profession_at(seat))[:steps].to_f
    end
  end
end
