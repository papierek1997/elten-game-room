require_relative 'deathmatch_audio'
require_relative '../../lib/deathmatch/audio'

module DeathmatchArrowAudioTest
  class Voice < RadarSoundProbe
    attr_reader :position, :events, :asset

    def initialize(asset, clock)
      super()
      @asset, @clock, @events, @position = asset, clock, [], 0.0
    end

    def position=(value)
      super
      @position = value
      record(:seek)
    end

    def play
      super
      @started = @clock.call
      record(:play)
    end

    def playing?
      duration = {'deathmatch_arrow_flight' => 0.17, 'deathmatch_arrow_flight_hit' => 2.1561875,
        'deathmatch_arrow_wall' => 2.3334166666666665}[@asset]
      super && (!duration || @position + @clock.call - @started < duration)
    end

    def pause
      super
      record(:pause)
    end

    def close
      super
      record(:close)
    end

    def record(action)
      @events << {time: @clock.call, action: action, offset: @position, volume: volume, pan: pan}
    end
  end

  class Program < RadarProgramProbe
    def initialize(clock)
      super()
      @clock = clock
    end

    def create_sound_from_asset(asset, loop:)
      sound = Voice.new(asset, @clock)
      @sounds << [asset, loop, sound]
      sound
    end

    def arrows
      @sounds.map(&:last).select { |sound| sound.asset.start_with?('deathmatch_arrow_') }
    end
  end

  class Timeline
    attr_reader :audio, :program, :frames, :state
    attr_accessor :now

    def initialize
      @now = 0.0
      clock = -> { @now }
      @program = Program.new(clock)
      @audio = GameRoomDeathmatch::Audio.new(@program, clock: clock)
      @audio.load
      @state = GameRoomDeathmatch::Engine.new(player_count: 2).snapshot.merge('fx' => [])
      @state['p'][0][0, 3] = [10, 10, 0]
      @frames = []
    end

    def update(row, paused: false)
      @state['a'] = row ? [row] : []
      @audio.update(@state, viewer: 0, paused: paused, radar_paused: true)
      @frames << {time: @now, row: row, voices: @program.arrows.map do |sound|
        {asset: sound.asset, playing: sound.playing?, offset: sound.position, closed: !!sound.closed,
          volume: sound.volume, pan: sound.pan}
      end}
    end

    def trace
      {frames: @frames, voices: @program.arrows.map { |sound| {asset: sound.asset, events: sound.events.dup} }}
    end
  end
end
