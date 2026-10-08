module GameRoomDeathmatch
  module BotDifficulty
    private

    def reset_sighting
      @sighting = @sighted_at = @burst_at = @aim_offset = nil
      @starts_fight = false
    end

    def difficulty_aim(engine, target, delta)
      identity = target && [engine.players.index { |player| player.equal?(target) }, target.deaths]
      if identity != @sighting
        reset_sighting
        @sighting, @sighted_at = identity, @combat_time if identity
        @starts_fight = @random.rand < @profile[:initiative] if identity
      end
      return [delta, false] unless identity
      damaged_at = engine.damage_sources(@seat)[identity.first]
      retaliating = damaged_at && damaged_at > @ignore_damage_before && engine.elapsed_time - damaged_at < 6.0
      ready = @combat_time - @sighted_at >= @profile[:reaction] && (@starts_fight || retaliating)
      return [delta, false] unless ready
      if !@burst_at || @combat_time - @burst_at >= @profile[:burst]
        @burst_at = @combat_time
        @aim_offset = (@random.rand * 2.0 - 1.0) * @profile[:error]
      end
      [(delta - @aim_offset + 180.0) % 360.0 - 180.0, true]
    end

    def reset_combat(engine)
      reset_sighting
      @ignore_damage_before = engine.elapsed_time
    end
  end
end
