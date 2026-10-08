class RadarSoundProbe
  attr_accessor :volume, :pan, :frequency
  attr_reader :plays, :seeks, :closed
  def initialize
    @frequency, @plays, @seeks = 48000, 0, 0
  end
  def position=(_value); @seeks += 1; end
  def play; @plays += 1; @playing = true; end
  def pause; @playing = false; end
  def playing?; !!@playing && !@closed; end
  def close; @closed = true; end
end

class RadarProgramProbe
  attr_reader :sounds, :managed, :released
  attr_accessor :enabled, :gain
  def initialize
    @sounds, @managed, @released = [], [], []
    @enabled, @gain = true, 1.0
  end
  def create_sound_from_asset(asset, loop:)
    sound = RadarSoundProbe.new
    @sounds << [asset, loop, sound]
    sound
  end
  def manage(sound); @managed << sound; end
  def release(sound); @released << sound; end
  private
  def game_room_sound_enabled?(_asset); @enabled; end
  def game_room_sound_volume(_asset); @gain; end
end
