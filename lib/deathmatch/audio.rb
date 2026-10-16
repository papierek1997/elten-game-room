require_relative 'engine'
require_relative 'world_audio'
require_relative 'spatial_audio'
require_relative 'profession_audio'
require_relative 'death_audio'
require_relative 'projectile_audio'
require_relative 'aim_audio'
require_relative 'character_voices'
require_relative '../game_sound_output'
require_relative 'echo_effect' if defined?(::SoundEffect)

module GameRoomDeathmatch
  class Audio
    include WorldAudio
    include SpatialAudio
    include ProfessionAudio
    include DeathAudio
    include ProjectileAudio
    include AimAudio
    RADAR_ASSET = 'deathmatch_radar'.freeze
    LOCATE_ASSET = 'deathmatch_locate'.freeze
    RADAR_FRIEND_ASSET = 'deathmatch_radar_friend'.freeze
    RADAR_ASSETS = {neutral: RADAR_ASSET, enemy: LOCATE_ASSET, friend: RADAR_FRIEND_ASSET,
      lock: AimAssist::SOUNDS.fetch(:target_lock)}.freeze
    RADAR_BACK_ASSETS = {neutral: 'deathmatch_radar_back', enemy: 'deathmatch_locate_back',
      friend: 'deathmatch_radar_friend_back'}.freeze

    RADAR_INTERVAL = AimAssist::RADAR_INTERVAL
    OUT_OF_RANGE_PITCH = 0.75
    ENEMY_RELOAD_GAIN = 0.9
    ENEMY_RELOAD_RANGE = 36.0
    OWN_STEP_GAIN = 0.4 * 1.2
    MAX_AMBIENT_VOICES = 8
    AMBIENT_RADIUS = 40.0
    EFFECT_ASSETS = %w[deathmatch_step1 deathmatch_step2 deathmatch_shot deathmatch_reload
      deathmatch_empty deathmatch_hit deathmatch_death deathmatch_spawn deathmatch_bump deathmatch_jump
      deathmatch_boundary].freeze
    SURFACE_BANKS = ((2..22).to_a + [36]).freeze
    SURFACE_REMAP = {1 => 20, 6 => 18, 7 => 16, 8 => 16, 9 => 21, 11 => 10, 12 => 10, 15 => 22, 17 => 14, 36 => 21}.freeze
    STEP_ASSETS = SURFACE_BANKS.flat_map { |tile| ["deathmatch_step_#{tile}_1", "deathmatch_step_#{tile}_2"] }.freeze
    AMBIENT_IDS = (%w[airloop birdsoutside ventil alarm2 scifi1 siren1 marching1 alarm1 farfclub nearaclub inclub
      jb2 fdoor1 jb1 jm1 jmbath bdoor1 crowd1 400] + (1..9).map { |id| "sobj#{id}" }).freeze
    AMBIENT_ASSETS = AMBIENT_IDS.map { |id| "deathmatch_ambient_#{id}" }.freeze
    WEAPON_NAME_ASSETS = Weapons::DATA.map { |definition| "rtr_weapon_name_#{definition.audio_id}".freeze }.freeze
    ASSETS = (EFFECT_ASSETS + STEP_ASSETS + AMBIENT_ASSETS + DOOR_ASSETS + PRESENT_ASSETS + WEAPON_ASSETS +
      WEAPON_NAME_ASSETS + RICOCHET_ASSETS + Professions::SOUNDS.values + RADAR_ASSETS.values +
      RADAR_BACK_ASSETS.values + CharacterVoices::ASSETS).compact.uniq.freeze
    EFFECTS = {'shot' => 'deathmatch_shot', 'reload' => 'deathmatch_reload',
      'empty' => 'deathmatch_empty',
      'spawn' => 'deathmatch_spawn', 'bump' => 'deathmatch_bump', 'boundary' => 'deathmatch_boundary',
      'jump' => 'deathmatch_jump', 'land' => 'deathmatch_step2'}.freeze

    def initialize(program, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      @program, @clock = program, clock
      @sounds, @frequencies, @sources, @step_voices = {}, {}, {}, {}
      @last_effect = 0
      @weapon_voices, @world_effect_voices = {}, {}
      @door_sounds, @door_entries = {}, []
      @present_sounds, @present_entries = {}, []
      @ambient_sounds, @ambient_entries = {}, []
      @radar_voices, @radar_pulses = {}, {}
      @weapon_name_sounds, @weapon_name_queue = {}, []
      @filters = {}.compare_by_identity
      @echo_effects = {}.compare_by_identity
      @voice_loops = {}.compare_by_identity
    end

    attr_reader :teams

    def character_voices=(values)
      @character_voices = values&.dup&.freeze
    end

    def teams=(teams)
      @teams = teams.is_a?(Array) ? teams.dup.freeze : nil
    end

    def map=(map)
      return if @map.equal?(map)
      clear_ambient
      clear_world
      @ambient_active = false
      @map = map
      @occlusion = nil
      @doors = map && map.respond_to?(:data) && map.respond_to?(:doors) ? Doors.new(map) : nil
      @closed_door_state = @doors&.state
      @door_labels = door_labels(map, @doors)
      @door_entries = Array(@doors&.definitions).each_with_index.map do |door, index|
        [door_asset(index, 'loop'), door[:x], door[:y]]
      end
      @ambient_entries = []
      if map && map.respond_to?(:ambient)
        Array(map.ambient).each do |entry|
          next unless entry.is_a?(Hash)
          asset, x, y = entry[:asset] || entry['asset'], entry[:x] || entry['x'], entry[:y] || entry['y']
          next unless AMBIENT_ASSETS.include?(asset) && [x, y].all? { |value| value.is_a?(Numeric) && value.finite? }
          @ambient_entries << [asset, x, y]
        end
      end
    end

    def load
      return if @loaded
      @loaded = true
    end

    def locate(seat)
      return false unless @loaded && @snapshot && seat.is_a?(Integer) && (target = @snapshot['p'][seat])
      unless @locator
        @locator = create_voice(LOCATE_ASSET, loop: false)
        return false unless @locator
        @locator_frequency = @locator.frequency
      end
      position_sound(@locator, LOCATE_ASSET, @locator_frequency, target[0], target[1], false, 'locate', restart: true)
      return false unless @locator.volume > 0
      restart(@locator)
      true
    end

    def announce_weapon(id, interrupt: false)
      stop_weapon_names if interrupt
      asset = @loaded && id.is_a?(Integer) && id >= 0 && WEAPON_NAME_ASSETS[id]
      return false unless asset && gain(asset) > 0
      @weapon_name_sounds[asset] = create_voice(asset, loop: false, own: true) unless @weapon_name_sounds.key?(asset)
      return false unless @weapon_name_sounds[asset]
      @weapon_name_queue << asset unless @weapon_name_queue.include?(asset)
      play_weapon_name
      true
    end

    def update(snapshot, viewer:, paused:, radar_paused: paused, frame_aim_target: nil)
      return unless @loaded
      return silence unless snapshot
      stop_weapon_names unless viewer == @viewer
      silence_aim unless viewer == @viewer
      @snapshot, @viewer = snapshot, viewer
      update_death_mix
      update_heartbeat(paused)
      if paused
        @last_effect = [@last_effect, snapshot.fetch('fx', []).map(&:first).max.to_i].max
        return silence(preserve_death: true)
      end
      @doors.apply_state(@closed_door_state) if @doors && !@doors.apply_state(snapshot['d'])
      update_aim(radar_paused, frame_aim_target)
      @ambient_active = !radar_paused
      @world_active = !radar_paused
      @arrows_active = true
      update_presents(snapshot)
      @door_sounds.each_value { |sound, _frequency| sound&.pause } if radar_paused
      last_effect = @last_effect
      snapshot.fetch('fx', []).each do |number, kind, seat, x, y, target|
        next unless number.is_a?(Integer) && number > last_effect
        @last_effect = [@last_effect, number].max
        next unless audible_profession_effect?(kind, seat, target)
        asset = if %w[step land].include?(kind)
          step_asset(kind, number, x, y)
        else
          character_voice_asset(kind, seat, number) || profession_effect_asset(kind) || EFFECTS[kind] ||
            world_effect_asset(kind, target) || weapon_effect_asset(kind, target, number)
        end
        asset = 'deathmatch_boundary' if kind == 'bump' && @map&.respond_to?(:id) && @map.id != 'arena'
        next unless asset && seat.is_a?(Integer) && seat.between?(0, 7)
        key = WORLD_EFFECTS.include?(kind) ? world_effect_key(asset, number) : [seat, asset]
        retire_weapon_voice(key, kind)
        retire_step_voice(key, asset.end_with?('1') ? 1 : 2) if kind == 'step' || kind == 'land'
        own = seat == @viewer && !WORLD_EFFECTS.include?(kind)
        sound = effect_sound(key, own, echo: own && %w[step land].include?(kind) && echo?)
        next unless sound
        @sources[key] = [x, y, kind]
        snap_direction(sound)
        mix(key, restart: true)
        next unless sound.volume > 0
        configure_echo(sound, number, asset)
        restart(sound)
      end
      tick
    end

    def tick
      play_weapon_name
      return unless @snapshot
      update_death_mix
      tick_heartbeat
      reap_spatial_voices
      update_arrow_audio if @arrows_active
      @sources.each_key { |key| mix(key) if @sounds[key]&.playing? }
      mix_ambient
      mix_doors
      mix_presents
      mix_aim
    end

    def silence(preserve_death: false)
      @arrows_active = false
      silence_arrows
      @heartbeat_paused = true
      stop_heartbeat
      stop_weapon_names
      silence_aim
      @ambient_active = false
      @world_active = false
      clear_presents
      @door_sounds.each_value { |sound, _frequency| sound&.pause }
      @ambient_sounds.each_value { |sound, _frequency| sound&.pause }
      @sounds.each do |key, sound|
        next if preserve_death && key[0] == @viewer && @sources[key]&.last == 'death' && sound&.playing?
        sound && spatial_voice?(sound) ? sound.stop : sound&.pause
        @sources.delete(key)
      end
    end

    def reset
      silence
      reset_death_mix
      clear_arrow_audio
      @last_effect = 0
      @snapshot = nil
      @doors&.apply_state(@closed_door_state)
    end

    def close
      silence
      clear_arrow_audio
      clear_ambient
      clear_world
      @sounds.each_value { |sound| release_sound(sound) }
      @sounds.clear
      @frequencies.clear
      @step_voices.clear
      @weapon_voices.clear
      @world_effect_voices.clear
      @radar_voices.each_value { |sound, _frequency| release_sound(sound) }
      @radar_voices.clear
      @weapon_name_sounds.each_value { |sound| release_sound(sound) }
      @weapon_name_sounds.clear
      release_sound(@locator)
      close_heartbeat
      @locator = nil
      @loaded = false
    end

    private

    def character_voice_asset(kind, seat, number)
      return unless seat.is_a?(Integer) && seat.between?(0, 7)
      CharacterVoices.asset(profession_at(seat), @character_voices&.[](seat), kind, number)
    end

    def play_weapon_name
      return set_volume(@weapon_name_current, gain(@weapon_name_asset).clamp(0.0, 1.0)) if @weapon_name_current&.playing?
      return if @weapon_name_queue.empty?
      asset = @weapon_name_asset = @weapon_name_queue.shift
      sound = @weapon_name_current = @weapon_name_sounds.fetch(asset)
      sound.pan = 0.0
      set_volume(sound, gain(asset).clamp(0.0, 1.0), restart: true)
      restart(sound)
    end

    def stop_weapon_names
      @weapon_name_queue.clear
      @weapon_name_current&.pause
      @weapon_name_current = @weapon_name_asset = nil
    end

    def release_sound(sound)
      return unless sound
      @filters.delete(sound)
      @echo_effects.delete(sound)
      @voice_loops.delete(sound)
      snap_direction(sound)
      sound.pause
      @program.release(sound) if @program.respond_to?(:release)
      sound.close
    end

    def clear_ambient
      @ambient_sounds.each_value { |sound, _frequency| release_sound(sound) }
      @ambient_sounds.clear
    end

    def mix_ambient
      unless @ambient_active
        @ambient_sounds.each_value { |sound, _frequency| sound&.pause }
        return
      end
      listener = @snapshot['p'][@viewer || 0]
      nearest = listener ? @ambient_entries.each_index.min_by(MAX_AMBIENT_VOICES) do |index|
        entry = @ambient_entries[index]
        Math.hypot(entry[1] - listener[0], entry[2] - listener[1])
      end : []
      nearest.select! do |index|
        entry = @ambient_entries[index]
        Math.hypot(entry[1] - listener[0], entry[2] - listener[1]) <= AMBIENT_RADIUS
      end
      (@ambient_sounds.keys - nearest).each do |index|
        sound, _frequency = @ambient_sounds.delete(index)
        release_sound(sound)
      end
      nearest.each do |index|
        asset, x, y = @ambient_entries[index]
        unless @ambient_sounds.key?(index)
          sound = create_voice(asset, loop: true)
          @ambient_sounds[index] = [sound, sound&.frequency]
        end
        sound, frequency = @ambient_sounds[index]
        next unless sound
        position_sound(sound, asset, frequency, x, y, false, 'ambient')
        if sound.volume > 0
          restart(sound) unless sound.playing?
        else
          sound.pause
        end
      end
    end

    def step_asset(kind, number, x, y)
      variant = kind == 'land' ? 2 : number % 2 + 1
      tile = @map&.surface_at(x, y)
      tile = 1 unless SURFACE_BANKS.include?(tile)
      tile = SURFACE_REMAP.fetch(tile, tile)
      return "deathmatch_step_#{tile}_#{variant}" if SURFACE_BANKS.include?(tile)
      "deathmatch_step#{variant}"
    end

    def retire_step_voice(key, variant)
      slot = [key[0], variant]
      previous = @step_voices[slot]
      if previous && previous != key
        sound = @sounds.delete(previous)
        release_sound(sound)
        @frequencies.delete(previous)
        @sources.delete(previous)
      end
      @step_voices[slot] = key
    end

    def effect_sound(key, own = false, echo: false)
      if @sounds.key?(key)
        sound = @sounds[key]
        return sound if sound.nil? || (spatial_voice?(sound) == (!own && hrtf?) &&
          @echo_effects.key?(sound) == (echo && sound.respond_to?(:effect_add)))
        release_sound(@sounds.delete(key))
      end
      sound = create_voice(key[1], loop: false, own: own)
      if sound && echo && sound.respond_to?(:effect_add)
        effect = EchoEffect.new
        sound.effect_buffer = :interactive
        sound.effect_add(effect)
        @echo_effects[sound] = effect
      end
      @sounds[key] = sound
      @frequencies[key] = sound.frequency if sound
      sound
    end

    def mix(key, restart: false)
      seat, asset = key
      x, y, kind = @sources.fetch(key)
      if kind == 'step' && (source = @snapshot['p'][seat])
        x, y = source[0], source[1]
      end
      position_sound(@sounds[key], asset, @frequencies[key], x, y, seat == @viewer && !WORLD_EFFECTS.include?(kind), kind, seat: seat, restart: restart)
    end

    def position_sound(sound, asset, frequency, x, y, own, kind, seat: nil, pitch: 1.0, restart: false)
      listener = @snapshot['p'][@viewer || 0]
      return set_volume(sound, 0.0, restart: restart) unless listener
      dx, dy = x - listener[0], y - listener[1]
      angle = listener[2] * Math::PI / 180.0
      distance = Math.hypot(dx, dy)
      right = dx * Math.cos(angle) - dy * Math.sin(angle)
      front = dx * Math.sin(angle) + dy * Math.cos(angle)
      pan = own ? 0.0 : (right / [distance, 1.0].max).clamp(-1.0, 1.0)
      rear = !own && front < -0.1
      level = own ? 0.65 : 1.0 / (1.0 + distance * 0.12)
      level = [1.0 - distance.floor / step_range(seat), 0.0].max if !own && %w[step land].include?(kind)
      level = 1.0 / (1.0 + distance * 0.06) if !own && kind == 'shot_15'
      level = self.class.radar_level(distance) if kind == 'radar'
      level *= OWN_STEP_GAIN if kind == 'step' && own
      level *= 0.3 if kind == 'ambient'
      level = DOOR_GAIN / (1.0 + distance * DOOR_ROLLOFF) if kind == 'door'
      level = distance < ENEMY_RELOAD_RANGE ? level * ENEMY_RELOAD_GAIN : 0.0 if !own && kind.to_s.start_with?('reload')
      level *= 0.7 if rear && kind != 'radar'
      units = own || level <= 0 || UNOCCLUDED_KINDS.include?(kind) ? 0.0 : occlusion_units(listener, x, y)
      level *= occlusion_gain(units)
      spatial = spatial_voice?(sound)
      if spatial
        sound.spatial_position = glide_direction(sound, spatial_direction(right, front, distance))
        sound.frequency = frequency * pitch if frequency && (sound.frequency - frequency * pitch).abs > 1e-6
      else
        sound.pan = pan
        sound.frequency = frequency * (rear && kind != 'radar' ? 0.85 : 1.0) * pitch
      end
      level, cutoff = death_mix(sound, level, occlusion_cutoff(units, spatial && rear), own, kind)
      set_volume(sound, (level * gain(asset)).clamp(0.0, 1.0), restart: restart)
      apply_filter(sound, cutoff, exact: @death_mix == 1.0)
    end

    def gain(asset)
      return 0.0 if @program.respond_to?(:game_room_sound_enabled?, true) && !@program.send(:game_room_sound_enabled?, asset)
      @program.respond_to?(:game_room_sound_volume, true) ? @program.send(:game_room_sound_volume, asset) : 1.0
    end

    def set_volume(sound, volume, restart: false)
      GameRoomSoundOutput.apply(@program, sound, volume, continuous: @voice_loops[sound] == true, restart: restart)
    end

    def self.radar_level(distance)
      return 0.0 if distance > Engine::RADAR_RANGE
      (1.0 - 0.75 * distance.floor / Engine::RADAR_RANGE).clamp(0.25, 1.0)
    end
  end
end
