require_relative 'occlusion'
require_relative 'echo_geometry'

module GameRoomDeathmatch
  module SpatialAudio
    FRONT = [0.0, 0.0, -1.0].freeze
    OCCLUSION_WALL_GAIN = 0.75
    OCCLUSION_GAIN_FLOOR = 0.15
    OCCLUSION_CUTOFF = 2800.0
    OCCLUSION_CUTOFF_FLOOR = 450.0
    REAR_CUTOFF = 5000.0
    CUTOFF_TOLERANCE = 0.05
    UNOCCLUDED_KINDS = %w[radar locate lock].freeze
    NEAR_FIELD = 3.0
    NEAR_LIFT = 0.75
    DIRECTION_GLIDE = 0.05

    def self.engine_ready?
      defined?(::Audio3DEffect) && ::Audio3DEffect.respond_to?(:load) && ::Audio3DEffect.load == true
    rescue StandardError
      false
    end

    def self.filter_ready?
      defined?(::BiquadFilterEffect) && ::BiquadFilterEffect.respond_to?(:available?) && ::BiquadFilterEffect.available? == true
    rescue StandardError
      false
    end

    def hrtf_available?
      @hrtf_available = @program.respond_to?(:create_spatial_sound_from_asset) && SpatialAudio.engine_ready? if @hrtf_available.nil?
      @hrtf_available
    end

    def hrtf?
      if @hrtf.nil?
        stored = @program.respond_to?(:deathmatch_hrtf?, true) ? @program.send(:deathmatch_hrtf?) : true
        @hrtf = stored != false
      end
      @hrtf && hrtf_available?
    end

    def toggle_hrtf
      return :unavailable unless hrtf_available?
      @hrtf = !hrtf?
      @program.send(:save_deathmatch_hrtf, @hrtf) if @program.respond_to?(:save_deathmatch_hrtf, true)
      rebuild_voices
      @hrtf ? :on : :off
    end

    def refresh_preferences
      changed = false
      if @program.respond_to?(:deathmatch_hrtf?, true)
        enabled = @program.send(:deathmatch_hrtf?) != false
        previous, @hrtf = @hrtf, enabled
        changed = !previous.nil? && previous != enabled
      end
      @aim_assist_setting = aim_assist_preference if respond_to?(:aim_assist_preference, true)
      previous_echo, @echo_settings = @echo_settings, echo_preferences
      changed ||= previous_echo && previous_echo[0] != @echo_settings[0]
      rebuild_voices if changed
    end

    private

    def echo_preferences
      values = @program.respond_to?(:deathmatch_preferences, true) ? @program.send(:deathmatch_preferences) : {}
      [values.fetch('echo', true), values.fetch('echo_strength', 6)]
    end

    def echo?
      return false unless defined?(EchoEffect)
      @echo_settings ||= echo_preferences
      @echo_settings[0] && EchoEffect.available?
    end

    def configure_echo(sound, number, asset)
      effect = @echo_effects[sound]
      listener = @snapshot['p'][@viewer || 0]
      return unless effect && listener
      reflection = EchoGeometry.reflections(*listener.first(3), number, map: @map, doors: @doors)
      effect.configure(**reflection, gain: 10**(@echo_settings[1] / 20.0),
        source_samples: (sound.length * sound.frequency).round, brightness: EchoCompensation.for(asset),
        front_profile: asset)
    end

    def rebuild_voices
      loaded = @loaded
      close
      load if loaded
    end

    def create_voice(asset, loop:, own: false)
      sound = @program.create_spatial_sound_from_asset(asset, position: FRONT, loop: loop) if !own && hrtf?
      sound ||= @program.create_sound_from_asset(asset, loop: loop)
      return unless sound
      @voice_loops[sound] = loop
      @program.manage(sound) if @program.respond_to?(:manage)
      attach_filter(sound) unless own
      sound
    end

    def spatial_voice?(sound)
      sound.respond_to?(:spatial?) && sound.spatial?
    end

    def restart(sound)
      if spatial_voice?(sound) || @echo_effects.key?(sound)
        sound.stop
      else
        sound.position = 0
      end
      sound.play
    end

    def attach_filter(sound)
      return if @filters.key?(sound)
      @filter_ready = SpatialAudio.filter_ready? if @filter_ready.nil?
      return unless @filter_ready && sound.respond_to?(:effect_add)
      effect = ::BiquadFilterEffect.new(filter: :low_pass, center: OCCLUSION_CUTOFF, enabled: false)
      sound.effect_add(effect)
      @filters[sound] = [effect, nil]
    rescue StandardError
      @filters[sound] = nil
    end

    def apply_filter(sound, cutoff, exact: false)
      entry = @filters[sound]
      return unless entry
      effect, current = entry
      if cutoff.nil?
        return if current.nil?
        effect.enabled = false
      else
        return if current == cutoff || !exact && current && (cutoff - current).abs <= current * CUTOFF_TOLERANCE
        effect.center = cutoff
        effect.enabled = true if current.nil?
      end
      entry[1] = cutoff
    rescue StandardError
      @filters[sound] = nil
    end

    def spatial_direction(right, front, distance)
      return FRONT if distance <= 1e-6
      lift = distance < NEAR_FIELD ? NEAR_LIFT * (1.0 - distance / NEAR_FIELD) : 0.0
      unit([right / distance * (1.0 - lift), lift, -front / distance * (1.0 - lift)])
    end

    def glide_direction(sound, target)
      @spatial_directions ||= {}.compare_by_identity
      now = @clock.call
      previous, at = @spatial_directions[sound] if sound.playing?
      direction = target
      if previous && previous.zip(target).sum { |old, new| old * new } > -0.5
        weight = ((now - at) / DIRECTION_GLIDE).clamp(0.0, 1.0)
        blended = previous.zip(target).map { |old, new| old + (new - old) * weight }
        direction = Math.sqrt(blended.sum { |value| value * value }) > 1e-3 ? unit(blended) : target
      end
      @spatial_directions[sound] = [direction, now]
      direction
    end

    def snap_direction(sound)
      @spatial_directions&.delete(sound)
    end

    def unit(vector)
      length = Math.sqrt(vector.sum { |value| value * value })
      vector.map { |value| value / length }
    end

    def occlusion
      @occlusion ||= Occlusion.new(@map, @doors, pillars: Engine::PILLARS)
    end

    def occlusion_units(listener, x, y)
      occlusion.units(listener[0], listener[1], x, y, @snapshot['d'])
    end

    def occlusion_gain(units)
      units > 0 ? [OCCLUSION_WALL_GAIN**units, OCCLUSION_GAIN_FLOOR].max : 1.0
    end

    def occlusion_cutoff(units, rear)
      cutoff = units > 0 ? [OCCLUSION_CUTOFF / (1.0 + units), OCCLUSION_CUTOFF_FLOOR].max : nil
      rear ? [cutoff || REAR_CUTOFF, REAR_CUTOFF].min : cutoff
    end

    def reap_spatial_voices
      @sounds.keys.each do |key|
        sound = @sounds[key]
        next unless sound && spatial_voice?(sound) && sound.finished?
        release_sound(@sounds.delete(key))
        @frequencies.delete(key)
        @sources.delete(key)
      end
    end
  end
end
