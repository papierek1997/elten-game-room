require_relative 'aim_assist'

module GameRoomDeathmatch
  module AimAudio
    attr_accessor :aim_approximate

    private

    def update_aim(radar_paused, frame_aim_target)
      @lock_target = radar_paused || !aim_assist? ? nil : AimAssist.target(@snapshot['p'], @viewer, map: @map, doors: @doors, teams: @teams, approximate: @aim_approximate)
      unless radar_paused || !aim_assist? || @lock_target
        # This is an exact local acquisition from the current physics step.
        # It expires on the next update; losing aim still cuts the sound.
        players = @snapshot['p']
        listener = players[@viewer] if @viewer.is_a?(Integer) && @viewer >= 0
        target = players[frame_aim_target] if frame_aim_target.is_a?(Integer) && frame_aim_target >= 0
        if listener && target && listener[3] > 0 && target[3] > 0 && target[10].zero? &&
            frame_aim_target != @viewer && !Engine.allies?(@teams, @viewer, frame_aim_target)
          @lock_target = frame_aim_target
        end
      end
      @aim_targets = {}
      return if radar_paused
      [false, true].each do |allies|
        next if allies && !@teams
        kind = allies ? :friend : (@teams ? :enemy : :neutral)
        Engine.radar_targets(@snapshot['p'], @viewer, map: @map, doors: @doors, teams: @teams, allies: allies).each do |seat, zone|
          @aim_targets[[kind, seat]] = [kind, seat, zone] unless seat == @lock_target
        end
      end
      @aim_targets[:lock] = [:lock, @lock_target, :front] if @lock_target
    end

    def mix_aim
      active = @aim_targets || {}
      (@radar_voices.keys - active.keys).each do |key|
        if key == :lock
          @radar_voices[key].first&.pause
        else
          release_sound(@radar_voices.delete(key).first)
        end
        @radar_pulses.delete(key)
      end
      now = @clock.call
      active.each { |key, (kind, seat, zone)| mix_aim_voice(key, kind, seat, zone, now) }
    end

    def mix_aim_voice(key, kind, seat, zone, now)
      row = @snapshot['p'][seat]
      due = !@radar_pulses[key] || now + 1e-9 >= @radar_pulses[key] + aim_interval(kind, row, zone)
      asset = (zone == :back ? self.class::RADAR_BACK_ASSETS : self.class::RADAR_ASSETS).fetch(kind)
      sound, frequency, playing_asset = radar_voice(key, asset, due)
      return unless sound
      position_sound(sound, playing_asset, frequency, row[0], row[1], false,
        kind == :lock ? 'lock' : 'radar', pitch: radar_pitch(kind, row, zone), restart: due)
      if sound.volume <= 0
        sound.pause
        @radar_pulses.delete(key)
      elsif due
        restart(sound)
        @radar_pulses[key] = now
      end
    end

    def radar_voice(key, asset, due)
      previous = @radar_voices[key]
      if previous && previous[2] != asset && due
        release_sound(previous.first)
        @radar_voices.delete(key)
      end
      @radar_voices[key] ||= begin
        sound = create_voice(asset, loop: false)
        [sound, sound&.frequency, asset]
      end
    end

    def silence_aim
      @aim_targets = {}
      @lock_target = nil
      @radar_pulses.clear
      @radar_voices.each_value { |sound, _frequency, _asset| sound&.pause }
    end

    def aim_assist?
      @aim_assist_setting = aim_assist_preference if @aim_assist_setting.nil?
      @aim_assist_setting
    end

    def aim_assist_preference
      values = @program.respond_to?(:deathmatch_preferences, true) ? @program.send(:deathmatch_preferences) : {}
      values.fetch('aim_assist', true) != false
    end

    def radar_pitch(kind, row, zone)
      return 1.0 if kind == :lock || kind == :friend || zone == :back
      listener = @snapshot['p'][@viewer]
      weapon = listener.length > 12 ? listener[12] : 0
      weapon = 0 unless weapon.is_a?(Integer) && weapon.between?(0, Weapons::DATA.length - 1)
      Math.hypot(row[0] - listener[0], row[1] - listener[1]) > Weapons.fetch(weapon).range ? self.class::OUT_OF_RANGE_PITCH : 1.0
    end

    def aim_interval(kind, row, zone)
      return AimAssist::LOCK_INTERVAL if kind == :lock
      return AimAssist::RADAR_INTERVAL if zone == :back
      listener = @snapshot['p'][@viewer]
      bearing = Math.atan2(row[0] - listener[0], row[1] - listener[1]) * 180.0 / Math::PI
      AimAssist.radar_interval((bearing - listener[2] + 180.0) % 360.0 - 180.0)
    end
  end
end
