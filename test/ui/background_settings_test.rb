require_relative '../support/game_option_encoding'

class Sound
  def initialize(path, **options); @path = path; end
  def opened?; File.file?(@path); end
  def close; @closed = true; end
end
module Dirs
  def self.documents; File.expand_path('../..',__dir__); end
end
class BackgroundSettingsFixture < GameRoomScreens::Settings
  attr_accessor :selected_file
  def get_file(_title, **options)
    raise 'MIDI extensions missing' unless %w[.mid .midi .rmi .opus .mp3].all? { |ext| options[:extensions].include?(ext) }
    selected_file
  end
end

checks={forms:0,checkbox_states:0,labels:0}
%w[en pl ru].each do |language|
  $option_host_language=language
  GameRoomTestLocalization.use_language(language)
  values=GameRoomPreferences.defaults([])
  screen=BackgroundSettingsFixture.new(values,games:[],program:EltenGameRoom.allocate)
  screen.selected_file=__FILE__
  Form.option_encoding_driver=lambda do |form|
    categories=form.fields.first
    categories.index=3
    categories.trigger(:move)
    picks=form.fields.select { |f| f.is_a?(Button) && f.label.to_s.include?(':') }
    raise 'Two background file selectors missing' unless picks.size==2
    picks.each do |pick|
      pick.trigger(:press)
      index=form.fields.index(pick)
      form.fields[index-1].checked=true
      form.fields[index+1].index=100-27
    end
    GameOptionEncodingFixture.driver(checks).call(form)
  end
  updated=screen.wait
  tracks=updated.fetch('background_music')
  raise 'Background edits lost' unless tracks.values.all? { |track| track=={'enabled'=>true,'file'=>__FILE__,'volume'=>27} }
  raise 'Settings mutated before Save' if values.key?('background_music')
  Form.option_encoding_driver=->(form) { form.cancel_button.trigger(:press) }
  raise 'Cancel did not discard edits' unless screen.wait.nil?
end
values = GameRoomPreferences.defaults([]).merge('background_music'=>{
  'game'=>{'enabled'=>true, 'file'=>__FILE__ + '.missing', 'volume'=>27}})
screen = BackgroundSettingsFixture.new(values, games: [], program: EltenGameRoom.allocate)
Form.option_encoding_driver = lambda do |form|
  # No visit to Sounds, and no attempt to replace the unavailable file.
  language = form.fields.find { |field| field.is_a?(ListBox) && field.header == 'Primary interface language' }
  language.index = (language.index + 1) % language.options.size
  form.accept_button.trigger(:press)
end
GameRoomTestLocalization.use_language('en')
updated = screen.wait
raise 'Missing background blocked unrelated settings' unless updated && updated['background_music']['game'] == values['background_music']['game']
raise 'Audio stream is not shared by the application runtime' unless EltenGameRoom.allocate.background_music.equal?(EltenGameRoom.background_music)

class FirstMusicOfferFixture < EltenGameRoom
  attr_accessor :saved, :answer, :events

  def self.game_music_pack
    Struct.new(:installed?).new(false)
  end

  def prepare_game_room_update(*); false; end
  def game_room_settings; saved; end
  def update_game_room_settings; yield saved; end
  def download_game_music; events << :download; end
  def load_lobby_history; events << :open; throw :reached_lobby; end

  def confirm(message)
    raise 'Download size missing from the first-launch offer' unless message.include?('84 MB')
    events << :offer
    yield if answer
  end
end

[false, true].each do |answer|
  saved, events = {}, []
  2.times do
    first_run = FirstMusicOfferFixture.allocate
    first_run.saved, first_run.answer, first_run.events = saved, answer, events
    GameRoomSingleInstance.enter(first_run, :notification_action, []) { events << :invitation }
    GameRoomSingleInstance.enter(first_run, :accept_invitation_from_widget, []) { events << :widget }
    catch(:reached_lobby) { first_run.send(:show_main_menu) }
  end
  expected = %i[invitation widget offer]
  expected << :download if answer
  expected.concat(%i[open invitation widget open])
  raise 'First-launch offer did not respect or remember the answer' unless events == expected
end

class MusicNoticeFixture < EltenGameRoom
  Pack = Struct.new(:installed?) do
    def install(_progress, _token)
      self[:installed?] = true
      :downloaded
    end
  end
  class << self
    attr_accessor :game_music_pack
  end
  attr_accessor :saved, :messages

  def prepare_game_room_update(*); false; end
  def game_room_settings; GameRoomPreferences.normalize(saved, []); end
  def update_game_room_settings; yield saved; end
  def background_music; Object.new.tap { |music| music.define_singleton_method(:update) { |**| } }; end
  def alert(message); messages << message; end
end

module EltenAPI::Tasks
  def self.run(**); yield; end
end

expected_notice = "Game soundtracks are ready. You can turn on music in Settings, under Sounds, or with Shift+F7."
MusicNoticeFixture.game_music_pack = MusicNoticeFixture::Pack.new(false)
fresh = MusicNoticeFixture.allocate
fresh.saved, fresh.messages = {'music_enabled' => false}, []
fresh.send(:show_installed_game_music_notice)
raise 'Notice was shown before the music was installed' unless fresh.messages.empty?
fresh.send(:download_game_music)
raise 'Download did not announce how to enable music' unless fresh.messages == [expected_notice] && !fresh.saved['music_enabled']

reopened = MusicNoticeFixture.allocate
reopened.saved, reopened.messages = fresh.saved, []
reopened.send(:show_installed_game_music_notice)
raise 'The completed download repeated the startup notice' unless reopened.messages.empty?

upgrade_notice = "Music in Power Games is now off by default. To turn it back on, press Shift+F7 or use Settings, under Sounds."
polish_upgrade_notice = "Muzyka w Power Games jest teraz domyślnie wyłączona. Aby ją ponownie włączyć, naciśnij Shift+F7 lub przejdź do sekcji Dźwięki w ustawieniach."
[
  [{}, 'en', [upgrade_notice]],
  [{'downloaded_game_music' => true}, 'pl', [polish_upgrade_notice]],
  [{'downloaded_game_music' => false}, 'en', []]
].each do |legacy_settings, language, expected_messages|
  GameRoomTestLocalization.use_language(language)
  updated = MusicNoticeFixture.allocate
  updated.saved = legacy_settings.merge('game_music_offered' => true, 'sound_volumes' => {'music' => 46})
  updated.messages = []
  GameRoomSingleInstance.enter(updated, :open_widget_table, []) do
    raise 'Upgrade notice did not match the previous soundtrack choice' unless updated.messages == expected_messages
    raise 'Music still plays after the update' if GameRoomPreferences.music_enabled?(updated.game_room_settings)
  end
  updated.send(:offer_game_music)
  raise 'The startup notice repeated in the lobby' unless updated.messages == expected_messages
  raise 'The update changed soundtrack volume' unless updated.game_room_settings.dig('sound_volumes', 'music') == 46
  raise 'Legacy soundtrack choice was retained after migration' if updated.saved.key?('downloaded_game_music')

  updated.saved['music_enabled'] = true
  reopened = MusicNoticeFixture.allocate
  reopened.saved, reopened.messages = updated.saved, []
  reopened.send(:show_installed_game_music_notice)
  raise 'Notice repeated on a later launch' unless reopened.messages.empty?
  raise 'A later launch turned off music again' unless GameRoomPreferences.music_enabled?(reopened.game_room_settings)
end
puts "Background settings: two independent native file selectors, MIDI filters, Save/Cancel, encoding and #{checks[:forms]} EN/PL/RU focus checks passed."
