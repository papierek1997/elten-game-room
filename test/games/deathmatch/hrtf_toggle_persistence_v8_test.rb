require_relative '../../support/ui'
require_relative '../../support/deathmatch_audio'

class Program
  def self.server_app(**options); @server_app_uuid = options.fetch(:uuid); end
  def self.server_app_uuid; @server_app_uuid; end
  def self.app_runtime; nil; end
end

module Session
  def self.name; 'Alice'; end
end

require_relative '../../../__app'
require_relative '../../../lib/deathmatch/client'
require_relative '../../../lib/deathmatch/audio'

class Audio3DEffect
  class << self
    attr_accessor :ready
    def load; ready; end
  end
end

class HrtfToggleSpatialSound < RadarSoundProbe
  attr_accessor :spatial_position
  def initialize(position)
    super()
    @spatial_position, @pan = position, 0.0
  end
  def spatial?; true; end
  def stop; @playing = false; end
  def finished?; !!@closed; end
end

class HrtfToggleSettingsStore
  attr_reader :reads, :writes, :contents

  def initialize
    @contents = JSON.generate({})
    @reads, @writes = 0, 0
  end

  def read_json(path, default:)
    raise "Unexpected settings path: #{path}" unless path == 'settings.json'
    @reads += 1
    JSON.parse(@contents)
  end

  def update_json(path, default:)
    state = read_json(path, default: default)
    result = yield state
    @contents = JSON.generate(result)
    @writes += 1
    JSON.parse(@contents)
  end

  def state
    JSON.parse(@contents)
  end
end

def assert(value, message)
  raise message unless value
end

def hrtf_toggle_program(store)
  EltenGameRoom.instance_variable_set(:@normalized_settings, nil)
  EltenGameRoom.instance_variable_set(:@volume_settings, nil)
  program = EltenGameRoom.allocate
  sounds = RadarProgramProbe.new
  program.define_singleton_method(:read_json) { |path, default:| store.read_json(path, default: default) }
  program.define_singleton_method(:update_json) do |path, default:, &operation|
    store.update_json(path, default: default, &operation)
  end
  program.define_singleton_method(:create_sound_from_asset) do |asset, loop:|
    sounds.create_sound_from_asset(asset, loop: loop)
  end
  program.define_singleton_method(:create_spatial_sound_from_asset) do |asset, position:, loop:|
    sound = HrtfToggleSpatialSound.new(position)
    sounds.sounds << [asset, loop, sound]
    sound
  end
  program.define_singleton_method(:manage) { |sound| sounds.manage(sound) }
  program.define_singleton_method(:release) { |sound| sounds.release(sound) }
  [program, sounds]
end

def hrtf_toggle_surface(program, game, audio)
  client = GameRoomDeathmatch::Client.new(program, game, audio: audio)
  spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena',
    players: %w[Alice Bob], viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  surface.on_deathmatch_command = client.method(:local_command)
  spoken = []
  surface.define_singleton_method(:speak) { |text| spoken << text }
  [surface, spoken]
end

def hrtf_toggle_live_sounds(probe)
  probe.sounds.map(&:last).reject(&:closed)
end

def hrtf_toggle_present(audio)
  state = GameRoomDeathmatch::Engine.new(player_count: 2).snapshot
  state['p'][0][0, 3] = [4.0, 4.0, 20.0]
  state['p'][1][0, 2] = [4.0, 8.0]
  audio.update(state, viewer: 0, paused: false)
end

def hrtf_toggle_press(surface, shortcut, audio)
  assert(surface.handle_command(shortcut.action_name, shortcut.payload || {}), 'Shift+H surface command was not handled')
  hrtf_toggle_present(audio)
end

cache_names = [:@normalized_settings, :@volume_settings]
saved_cache = cache_names.to_h { |name| [name, [EltenGameRoom.instance_variable_defined?(name), EltenGameRoom.instance_variable_get(name)]] }
Audio3DEffect.ready = true
audios, writers = [], []
begin
  app_path = File.expand_path('../../../__app.rb', __dir__)
  [:deathmatch_hrtf?, :save_deathmatch_hrtf, :game_room_settings, :update_game_room_settings].each do |name|
    method = EltenGameRoom.instance_method(name)
    assert(method.owner == EltenGameRoom && File.expand_path(method.source_location.first) == app_path,
      "#{name} is not the real __app.rb implementation")
  end
  preferences_path = File.expand_path('../../../lib/game_room_preferences.rb', __dir__)
  assert(File.expand_path(GameRoomPreferences.method(:normalize).source_location.first) == preferences_path,
    'GameRoomPreferences.normalize is not the real implementation')
  puts 'PASS real __app.rb settings methods and GameRoomPreferences are loaded without replacements'

  game = GameRoomGames::Deathmatch.new
  replay = game.replay({'__players' => %w[Alice Bob], 'options' => '{}', '__insertion_user' => 'Alice'}, [],
    GameRepository.new(nil, transport: Object.new))
  shortcuts = game.custom_game_shortcuts(replay, 'Alice')
  matches = shortcuts.select { |shortcut| shortcut.key == 'h' && shortcut.modifiers == [:shift] }
  assert(matches.length == 1, 'Deathmatch must register exactly one Shift+H shortcut')
  shortcut = matches.first
  assert(shortcut.kind == :surface && shortcut.action_name == 'hrtf', 'Real Shift+H shortcut does not target the hrtf surface command')
  puts 'PASS real Deathmatch Shift+H shortcut maps to the hrtf surface command'

  [:direct, :volume_writer].each do |mode|
    store = HrtfToggleSettingsStore.new
    program, sounds = hrtf_toggle_program(store)
    assert(store.state.empty?, "#{mode}: default fixture is not empty")
    assert(program.send(:deathmatch_hrtf?) == true, "#{mode}: empty settings do not enable HRTF by default")
    writers << EltenGameRoom.volume_settings(program) if mode == :volume_writer
    audio = GameRoomDeathmatch::Audio.new(program)
    audios << audio
    audio.load
    hrtf_toggle_present(audio)
    assert(audio.hrtf? == true, "#{mode}: real Audio ignores default HRTF on a capable host")
    assert(hrtf_toggle_live_sounds(sounds).any? { |sound| sound.is_a?(HrtfToggleSpatialSound) },
      "#{mode}: enabled HRTF does not create a spatial voice")
    assert(store.writes.zero?, "#{mode}: loading default HRTF writes settings")
    puts "PASS #{mode}: empty settings enable real Audio HRTF and spatial voices without a write"

    surface, spoken = hrtf_toggle_surface(program, game, audio)
    hrtf_toggle_press(surface, shortcut, audio)
    assert(audio.hrtf? == false, "#{mode}: first Shift+H did not toggle Audio off through Surface and Client")
    assert(spoken == ['3D sound off.'], "#{mode}: first Shift+H did not speak 3D sound off")
    assert(store.state['deathmatch_hrtf'] == false, "#{mode}: first Shift+H did not persist false in settings.json")
    assert(store.writes == 1, "#{mode}: first Shift+H must write settings exactly once")
    assert(program.send(:deathmatch_hrtf?) == false, "#{mode}: program settings cache still reports HRTF enabled")
    assert(hrtf_toggle_live_sounds(sounds).all? { |sound| !sound.is_a?(HrtfToggleSpatialSound) },
      "#{mode}: switching HRTF off kept spatial voices")
    hrtf_toggle_press(surface, shortcut, audio)
    assert(audio.hrtf? == true, "#{mode}: second Shift+H did not toggle Audio on")
    assert(spoken == ['3D sound off.', '3D sound on.'], "#{mode}: second Shift+H did not speak 3D sound on")
    assert(store.state['deathmatch_hrtf'] == true, "#{mode}: second Shift+H did not persist true in settings.json")
    assert(store.writes == 2, "#{mode}: second Shift+H must write settings exactly once")
    assert(program.send(:deathmatch_hrtf?) == true, "#{mode}: program settings cache still reports HRTF disabled")
    assert(hrtf_toggle_live_sounds(sounds).any? { |sound| sound.is_a?(HrtfToggleSpatialSound) },
      "#{mode}: switching HRTF on did not rebuild spatial voices")
    puts "PASS #{mode}: Shift+H uses real Surface and Client, speaks off/on, persists false/true and rebuilds voices"

    hrtf_toggle_press(surface, shortcut, audio)
    assert(store.state['deathmatch_hrtf'] == false, "#{mode}: HRTF was not off before saving an unrelated setting")
    program.send(:update_game_room_settings) do |state|
      state['sound_volumes'] = GameRoomPreferences.sound_volumes(state).merge('game' => 65)
      state
    end
    assert(store.state.dig('sound_volumes', 'game') == 65, "#{mode}: unrelated sound volume was not saved")
    assert(store.state['deathmatch_hrtf'] == false, "#{mode}: unrelated settings save dropped or flipped HRTF off")
    assert(program.send(:game_room_settings)['deathmatch_hrtf'] == false,
      "#{mode}: normalized settings lost HRTF after an unrelated save")
    puts "PASS #{mode}: unrelated Game Room volume save preserves HRTF off in settings.json and normalized cache"

    writers.each(&:close)
    fresh, fresh_sounds = hrtf_toggle_program(store)
    assert(!fresh.equal?(program), "#{mode}: restart reused the original program")
    assert(cache_names.all? { |name| EltenGameRoom.instance_variable_get(name).nil? },
      "#{mode}: restart retained class-level settings caches")
    reads = store.reads
    fresh.send(:game_room_settings, reload: true)
    assert(store.reads > reads, "#{mode}: fresh program did not reload settings.json")
    assert(fresh.send(:deathmatch_hrtf?) == false, "#{mode}: fresh program lost persisted HRTF off")
    fresh_audio = GameRoomDeathmatch::Audio.new(fresh)
    audios << fresh_audio
    fresh_audio.load
    hrtf_toggle_present(fresh_audio)
    assert(fresh_audio.hrtf? == false, "#{mode}: fresh Audio ignored persisted HRTF off")
    voices = hrtf_toggle_live_sounds(fresh_sounds)
    assert(!voices.empty? && voices.all? { |sound| !sound.is_a?(HrtfToggleSpatialSound) },
      "#{mode}: fresh Audio with HRTF off did not create plain voices only")
    puts "PASS #{mode}: fresh program clears caches, reloads persisted HRTF off and creates only plain Audio voices"

    fresh_surface, fresh_spoken = hrtf_toggle_surface(fresh, game, fresh_audio)
    hrtf_toggle_press(fresh_surface, shortcut, fresh_audio)
    assert(fresh_audio.hrtf? == true && fresh_spoken == ['3D sound on.'], "#{mode}: Shift+H after restart did not enable HRTF with speech")
    assert(store.state['deathmatch_hrtf'] == true, "#{mode}: enabling HRTF after restart was not persisted")
    restored, restored_sounds = hrtf_toggle_program(store)
    reads = store.reads
    restored.send(:game_room_settings, reload: true)
    assert(store.reads > reads, "#{mode}: second fresh program did not read settings.json")
    assert(restored.send(:deathmatch_hrtf?) == true, "#{mode}: second fresh program lost persisted HRTF on")
    restored_audio = GameRoomDeathmatch::Audio.new(restored)
    audios << restored_audio
    restored_audio.load
    hrtf_toggle_present(restored_audio)
    assert(restored_audio.hrtf? == true, "#{mode}: second fresh Audio did not restore HRTF on")
    assert(hrtf_toggle_live_sounds(restored_sounds).any? { |sound| sound.is_a?(HrtfToggleSpatialSound) },
      "#{mode}: second fresh Audio did not restore spatial voices")
    puts "PASS #{mode}: Shift+H enables HRTF after restart and another fresh program restores spatial Audio"

    Audio3DEffect.ready = false
    unavailable, unavailable_sounds = hrtf_toggle_program(store)
    unavailable_audio = GameRoomDeathmatch::Audio.new(unavailable)
    audios << unavailable_audio
    unavailable_audio.load
    hrtf_toggle_present(unavailable_audio)
    assert(unavailable_audio.hrtf? == false, "#{mode}: missing Steam Audio still enables HRTF")
    unavailable_surface, unavailable_spoken = hrtf_toggle_surface(unavailable, game, unavailable_audio)
    before, writes = store.contents.dup, store.writes
    hrtf_toggle_press(unavailable_surface, shortcut, unavailable_audio)
    assert(unavailable_spoken == ['3D sound is not available in this version of ELTEN.'],
      "#{mode}: missing Steam Audio did not speak the unavailable message")
    assert(store.writes == writes, "#{mode}: unavailable Shift+H wrote settings.json")
    assert(store.contents == before, "#{mode}: unavailable Shift+H changed stored settings")
    assert(unavailable_audio.hrtf? == false, "#{mode}: unavailable Shift+H enabled HRTF")
    assert(hrtf_toggle_live_sounds(unavailable_sounds).none? { |sound| sound.is_a?(HrtfToggleSpatialSound) },
      "#{mode}: missing Steam Audio created a spatial voice")
    Audio3DEffect.ready = true
    puts "PASS #{mode}: missing Steam Audio reports unavailable through Shift+H without any settings write"
  end
ensure
  audios.each(&:close)
  writers.each(&:close)
  Audio3DEffect.ready = true
  saved_cache.each do |name, (existed, value)|
    if existed
      EltenGameRoom.instance_variable_set(name, value)
    elsif EltenGameRoom.instance_variable_defined?(name)
      EltenGameRoom.remove_instance_variable(name)
    end
  end
end
