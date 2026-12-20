require_relative '../../lib/background_music'
require_relative '../../lib/game_sound_output'
require_relative '../../lib/mania_pisania/settings'
require_relative '../../lib/mania_pisania/survival_music'

class BackgroundSoundProbe
  attr_accessor :volume
  attr_reader :played, :closed
  def opened?; true; end
  def play; @played = true; end
  def close; @closed = true; end
  def closed?; @closed == true; end
end

tracks = {'general' => {'enabled' => true, 'file' => __FILE__, 'volume' => 20},
  'game' => {'enabled' => true, 'file' => __FILE__, 'volume' => 60}}
values = {'background_music' => tracks, 'sound_volumes' => {'all' => 50}}
sounds = []
registrations = []
music = GameRoomBackgroundMusic.new(settings: -> { values }, register: ->(resource) { registrations << resource },
  open_sound: ->(_path) { sounds << BackgroundSoundProbe.new; sounds.last })
music.update
raise 'Silent runtime registered a native resource' unless registrations.empty?
music.enter
raise 'Music played by default' unless sounds.empty?
values['music_enabled'] = true
music.update
raise 'general not playing' unless sounds.last.played && sounds.last.volume == 0.1
music.enter
music.leave
raise 'nested form restarted music' unless sounds.size == 1 && !sounds.last.closed
owner = Object.new
music.game(owner, Struct.new(:finished?).new(false))
raise 'did not switch to game' unless sounds.size == 2 && sounds.first.closed && sounds.last.volume == 0.3
music.game(owner, Struct.new(:finished?).new(false))
raise 'replay restarted loop' unless sounds.size == 2
music.game(owner, Struct.new(:finished?).new(true))
raise 'did not restore general' unless sounds.size == 3 && sounds[1].closed
values['background_music']['general']['volume'] = 80
music.update
raise 'volume restarted stream' unless sounds.size == 3 && sounds.last.volume == 0.4
music.leave_game(owner)
music.leave
raise 'stream leaked on exit' unless sounds.last.closed
music.close
values['background_music']['general']['file'] = __FILE__ + '.missing'
music.enter
music.update
raise 'failed file retried on every update' unless sounds.size == 3
music.close
music.enter
one, two = Object.new, Object.new
values['background_music']['general']['file'] = __FILE__
music.game(one, Struct.new(:finished?).new(false))
music.game(two, Struct.new(:finished?).new(false))
shared = sounds.last
music.leave_game(one)
raise 'A second active game lost its background' unless sounds.last.equal?(shared) && !shared.closed
music.leave_game(two)
raise 'General did not return after last game' unless shared.closed
music.close
raise 'Multiple registrations for the same runtime' unless registrations == [music]
defaults = GameRoomPreferences.background_music({})
raise 'background enabled by default' if defaults.values.any? { |track| track['enabled'] }
invalid = GameRoomPreferences.background_music('background_music'=>{'general'=>{'file'=>"bad\0path",'enabled'=>true,'volume'=>0}})
raise 'Malformed file or explicit zero mishandled' unless invalid['general']['file']=='' && invalid['general']['volume']==0
attempts=0
retry_music=GameRoomBackgroundMusic.new(settings:-> {values},open_sound:->(_path) {
  attempts+=1
  raise IOError,'temporarily unavailable' if attempts==1
  BackgroundSoundProbe.new
})
retry_music.enter
retry_music.update
raise 'Failed stream retried without an explicit request' unless attempts==1
retry_music.update(retry_failed:true)
raise 'Explicit settings save could not retry an unavailable file' unless attempts==2
retry_music.close
covered = true
values['background_game_sounds'] = 'all'
type = Class.new
type.define_singleton_method(:normalized_settings) { values }
output = GameRoomSoundOutput.new(type.new, audio_game: false, covered: -> { covered })
probe = BackgroundSoundProbe.new
muted = GameRoomBackgroundMusic.new(settings: -> { values }, open_sound: ->(_path) { probe })
muted.game(owner, Struct.new(:finished?).new(false), output: output)
raise 'Music played over the covered game' unless probe.played && probe.volume.zero?
covered = false
output.tick
raise 'Music did not resume at its original volume' unless probe.volume == 0.3 && !probe.closed?
covered = true
output.tick
raise 'Music ignores later changes to window focus' unless probe.volume.zero?
muted.close
output.close

values = {'sound_volumes' => {'all' => 50}, 'background_music' => tracks, 'music_enabled' => true}
values['background_music']['game']['enabled'] = false
requested = []
opened = []
downloaded = GameRoomBackgroundMusic.new(settings: -> { values },
  downloaded_track: ->(id) { requested << id; __FILE__ if id == 'mania_pisania' },
  open_sound: ->(path) { opened << path; BackgroundSoundProbe.new })
replay = Struct.new(:finished?).new(false)
downloaded.enter
downloaded.game(owner, replay, game_id: 'mania_pisania')
raise 'Downloaded game soundtrack did not start' unless opened.size == 2 && requested == ['mania_pisania']
downloaded.game(owner, replay, game_id: 'mania_pisania', background_allowed: false)
values['background_music']['game']['enabled'] = true
downloaded.update
raise 'A background started in Survival' unless opened.size == 2 && requested == ['mania_pisania']
downloaded.leave_game(owner)
raise 'Menu background did not resume after Survival' unless opened.size == 3
downloaded.game(owner, replay, game_id: 'mania_pisania')
raise 'Custom file did not take priority' unless opened.size == 4 && requested == ['mania_pisania']
values['background_music']['game']['enabled'] = false
values['music_enabled'] = false
downloaded.update
raise 'Downloaded soundtrack ignored opt-out' unless opened.size == 4 && requested == ['mania_pisania']
downloaded.close

values['music_enabled'] = true
pack_installed = true
pack_sounds = []
music = GameRoomBackgroundMusic.new(settings: -> { values },
  downloaded_track: ->(_id) { __FILE__ if pack_installed },
  open_sound: ->(_path) { pack_sounds << BackgroundSoundProbe.new; pack_sounds.last })
music.game(owner, replay, game_id: 'uno')
music.without_downloaded_tracks do
  raise 'The downloaded file is still open during removal' unless pack_sounds.first.closed?
  music.update
  raise 'The downloaded file was reopened during removal' unless pack_sounds.size == 1
  pack_installed = false
end
raise 'The removed pack started playing again' unless pack_sounds.size == 1
music.close
music.enter
custom = pack_sounds.last
music.without_downloaded_tracks(owned_file: ->(_path) { false }) { raise 'Unrelated custom stream stopped' if custom.closed? }
music.without_downloaded_tracks(owned_file: ->(path) { File.identical?(path, __FILE__) }) do
  music.update
  raise 'A pack file selected as custom background was still open' unless custom.closed? && pack_sounds.last.equal?(custom)
end
music.close

values['sound_volumes']['music'] = 50
music.enter
raise 'Game music gain altered the menu background' unless pack_sounds.last.volume == 0.4
values['background_music']['game']['enabled'] = true
music.game(owner, replay, game_id: 'uno')
raise 'Game music gain did not scale the custom soundtrack' unless pack_sounds.last.volume == 0.15
values['background_music']['game']['enabled'] = false
pack_installed = true
music.update
raise 'Game music gain did not scale the downloaded soundtrack' unless pack_sounds.last.volume == 0.15
values['sounds_muted'] = true
music.update
raise 'Master mute left the soundtrack playing' unless pack_sounds.last.closed?
values['sounds_muted'] = false
music.update
raise 'Resuming sound did not restore both configured levels' unless pack_sounds.last.volume == 0.15 && !pack_sounds.last.closed?
music.close

timed_sound = Class.new(BackgroundSoundProbe) do
  attr_accessor :position
  def length; 8.0; end
  def frequency; 44_100; end
  def frequency_attribute; @frequency_attribute ||= Struct.new(:value).new; end
  def playing?; played; end
end.new
timed_program = Object.new
sound_settings = GameRoomPreferences.normalize({}, [])
timed_program.define_singleton_method(:create_sound_from_asset) { |*, **| timed_sound }
timed_program.define_singleton_method(:manage) { |_| }
timed_program.define_singleton_method(:release) { |sound, close:| sound.close if close }
timed_program.define_singleton_method(:read_json) { |_path, default:| default }
timed_program.define_singleton_method(:write_json) { |_path, _values| true }
timed_program.define_singleton_method(:game_room_sound_volume) do |asset|
  GameRoomPreferences.sound_volume(sound_settings, asset)
end
timed_program.define_singleton_method(:game_room_music_gain) do
  GameRoomPreferences.music_enabled?(sound_settings) ? sound_settings.fetch('sound_volumes').fetch('music') / 100.0 : 0.0
end
typing_settings = GameRoomTyping::Settings.new(timed_program)
timed = GameRoomTyping::SurvivalMusic.new(timed_program, difficulty: 'easy', settings: typing_settings)
timed.start(rate: 1.25, position: 2.0)
raise 'Survival timer was silent with the default settings' unless timed_sound.volume == 1.0

sound_settings['music_enabled'] = true
sound_settings['sound_volumes']['music'] = 25
timed.update_volume
raise 'The soundtrack slider changed the Survival timer' unless timed_sound.volume == 1.0
sound_settings['music_enabled'] = false
timed.update_volume
raise 'The soundtrack switch muted the Survival timer' unless timed_sound.volume == 1.0
sound_settings['sound_volumes']['game'] = 25
timed.update_volume
raise 'Survival timer ignored the game sound level' unless timed_sound.volume == 0.25
sound_settings['sound_volumes']['game'] = 100

typing_settings.save('music_volume' => 80)
sound_settings['sound_volumes']['all'] = 50
timed.update_volume
raise 'Survival timer ignored its volume or the master level' unless timed_sound.volume == 0.4
sound_settings['sounds_muted'] = true
timed.update_volume
raise 'Muting Survival music altered round timing' unless timed_sound.volume.zero? && timed_sound.playing? &&
  timed_sound.position == 2.0 && timed_sound.frequency_attribute.value == 55_125.0
sound_settings['sounds_muted'] = false
timed.update_volume
raise 'Unmuting did not restore the Survival timer volume' unless timed_sound.volume == 0.4
timed.close
puts 'Background music: local loops, nested forms, game transition, volume, cleanup and unavailable file passed.'
