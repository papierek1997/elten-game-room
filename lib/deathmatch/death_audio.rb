module GameRoomDeathmatch
  module DeathAudio
    DEATH_CUTOFF = 500.0
    DEATH_GAIN = 0.3
    DEATH_FADE_IN = 0.25
    DEATH_FADE_OUT = 0.3
    OPEN_CUTOFF = 20_000.0

    private

    def dead_listener?
      player = @viewer && @snapshot&.dig('p', @viewer)
      player && player[3] <= 0
    end

    def update_death_mix
      now = @clock.call
      if @death_mix_viewer != @viewer
        reset_death_mix
        @death_mix_viewer = @viewer
      end
      if @death_mix_at
        duration = @death_mix_target == 1.0 ? DEATH_FADE_IN : DEATH_FADE_OUT
        elapsed = ((now - @death_mix_at) / duration).clamp(0.0, 1.0)
        @death_mix = @death_mix_from + (@death_mix_target - @death_mix_from) * elapsed
      end
      target = dead_listener? ? 1.0 : 0.0
      return if @death_mix_target == target
      @death_mix_from = @death_mix.to_f
      @death_mix_target, @death_mix_at = target, now
    end

    def reset_death_mix
      @death_mix = @death_mix_from = @death_mix_target = 0.0
      @death_mix_at = @death_mix_viewer = nil
    end

    def death_mix(sound, level, cutoff, own, kind)
      return [level, cutoff] if own && kind == 'death'
      return [dead_listener? ? 0.0 : level, cutoff] if %w[radar locate lock].include?(kind)
      amount = @death_mix.to_f
      if amount > 0
        level *= 1.0 + (DEATH_GAIN - 1.0) * amount
        death_cutoff = OPEN_CUTOFF + (DEATH_CUTOFF - OPEN_CUTOFF) * amount
        cutoff = cutoff ? [cutoff, death_cutoff].min : death_cutoff
        attach_filter(sound) unless @filters.key?(sound)
      end
      [level, cutoff]
    end
  end
end
