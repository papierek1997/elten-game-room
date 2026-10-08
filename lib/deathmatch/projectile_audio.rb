module GameRoomDeathmatch
  module ProjectileAudio
    ARROW_FLIGHT_DURATION = 0.17
    ARROW_IMPACTS = {1 => 1.04, 2 => 0.668}.freeze

    private

    def update_arrow_audio
      @arrow_voices ||= {}
      @arrow_completed ||= {}
      rows = @snapshot.fetch('a', [])
      current = rows.map(&:first)
      (@arrow_voices.keys - current).each { |id| release_arrow_voice(id) }
      rows.each do |row|
        id, seat, x, y, kind, eta, done = row
        played = id <= @arrow_completed.fetch(seat, -1) || !@arrow_audio_primed && done == 1
        entry = @arrow_voices[id] ||= {row: nil, played: played}
        if entry[:row] != row
          entry[:deadline] = @clock.call + eta
          entry[:row] = row.dup
        end
        position_arrow_sound(entry[:flight], x, y) if entry.dig(:flight, :sound)
        if done == 1
          complete_arrow_audio(entry, kind, x, y)
          @arrow_completed[seat] = [id, @arrow_completed.fetch(seat, -1)].max
        elsif !entry[:played]
          prepare_arrow_audio(entry, x, y)
        end
      end
      @arrow_audio_primed = true
    end

    def prepare_arrow_audio(entry, x, y)
      remaining = entry[:deadline] - @clock.call
      flight = entry[:flight] ||= {}
      elapsed = flight[:started] ? @clock.call - flight[:started] : 0.0
      offset = [ARROW_FLIGHT_DURATION - remaining, flight[:offset].to_f + elapsed, 0.0].max
      return if offset >= ARROW_FLIGHT_DURATION
      sound = arrow_voice(flight, :arrow_flight)
      return unless sound
      position_arrow_sound(flight, x, y, restart: !flight[:playing])
      if !flight[:playing] || offset - flight[:offset].to_f - elapsed > 0.005
        sound.position = offset
        sound.play
        flight[:offset], flight[:started], flight[:playing] = offset, @clock.call, true
      end
    end

    def complete_arrow_audio(entry, kind, x, y)
      return if entry[:played]
      entry[:played] = true
      return if kind.zero?
      impact = entry[:impact] ||= {}
      sound = arrow_voice(impact, kind == 2 ? :arrow_wall : :arrow_flight_hit)
      return unless sound
      position_arrow_sound(impact, x, y, restart: true)
      sound.position = ARROW_IMPACTS.fetch(kind)
      sound.play
    end

    def arrow_voice(entry, name)
      asset = Professions::SOUNDS.fetch(name)
      unless entry[:sound]
        entry[:sound] = create_voice(asset, loop: false)
        entry[:asset], entry[:frequency] = asset, entry[:sound]&.frequency
      end
      entry[:sound]
    end

    def position_arrow_sound(entry, x, y, restart: false)
      sound = entry[:sound]
      position_sound(sound, entry[:asset], entry[:frequency], x, y, false, 'arrow', restart: restart)
      sound.frequency = entry[:frequency] unless spatial_voice?(sound)
    end

    def release_arrow_voice(id)
      entry = @arrow_voices.delete(id)
      [:flight, :impact].each { |role| release_sound(entry.dig(role, :sound)) }
    end

    def silence_arrows
      (@arrow_voices || {}).each_value do |entry|
        [:flight, :impact].each do |role|
          next unless (voice = entry[role])
          voice[:sound]&.pause
          voice[:playing] = false
        end
      end
    end

    def clear_arrow_audio
      (@arrow_voices || {}).keys.each { |id| release_arrow_voice(id) }
      @arrow_completed = {}
      @arrow_audio_primed = false
    end
  end
end
