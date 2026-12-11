require_relative 'game_room_preferences'

# One local stream for this application runtime. Only the active UI calls it.
class GameRoomBackgroundMusic
  def initialize(settings:, register: nil, downloaded_track: ->(_id) { nil },
    open_sound: ->(path) { ::Sound.new(path, loop: true, sample: false) })
    @settings, @open_sound = settings, open_sound
    @register = register
    @downloaded_track = downloaded_track
    @depth, @games = 0, {}
  end

  def enter
    @depth += 1
    update
  end

  def leave
    @depth = [@depth - 1, 0].max
    update
  end

  def game(owner, replay, game_id: nil, output: nil, background_allowed: true)
    return leave_game(owner) if replay.finished?
    @games[owner] = [output, game_id, background_allowed]
    update
  end

  def leave_game(owner)
    return unless @games.key?(owner)
    @games.delete(owner)
    update
  end

  def without_downloaded_tracks(owned_file: ->(_file) { false })
    previous = @downloaded_tracks_suspended
    @downloaded_tracks_suspended = owned_file
    update
    yield
  ensure
    @downloaded_tracks_suspended = previous
    update(retry_failed: true)
  end

  def update(retry_failed: false)
    values = @settings.call
    tracks = GameRoomPreferences.background_music(values)
    kind = @games.empty? ? 'general' : 'game'
    output, game_id, background_allowed = @games.values.last
    track = tracks.fetch(kind)
    levels = GameRoomPreferences.sound_volumes(values)
    volume = track['volume'] * GameRoomPreferences.master_sound_level(values) / 10_000.0
    volume *= levels.fetch('music') / 100.0 if kind == 'game'
    if GameRoomPreferences.music_enabled?(values) && (@depth > 0 || !@games.empty?) &&
        background_allowed != false && volume > 0
      file = track['file'] if track['enabled'] && !track['file'].empty?
      file = nil if file && @downloaded_tracks_suspended&.call(file)
      if game_id && !@downloaded_tracks_suspended
        file ||= @downloaded_track.call(game_id)
      end
      desired = [kind, file, output] if file
    end
    if desired != @desired || (retry_failed && desired && !@sound)
      stop
      @desired = desired
      if desired
        path = File.expand_path(file)
        raise IOError, 'Background audio file is unavailable' unless File.file?(path)
        @register&.call(self)
        @register = nil
        @sound = @open_sound.call(path)
        raise IOError, 'Background audio format could not be opened' unless @sound&.opened?
        set_volume(output, volume)
        @sound.play
      end
    elsif @sound && @volume != volume
      set_volume(output, volume)
    end
  rescue IOError, SystemCallError, ArgumentError => error
    stop
    Log.warning("Power Games background music: #{error.message}") if defined?(Log)
  end

  def close
    @depth, @games, @desired = 0, {}, nil
    stop
  end

  private

  def set_volume(output, volume)
    if output
      output.apply(@sound, volume, continuous: true, restart: true, silent: false)
    else
      @sound.volume = volume
    end
    @volume = volume
  end

  def stop
    sound, @sound = @sound, nil
    @volume = nil
    sound&.close
  end
end
