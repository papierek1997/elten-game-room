require_relative '../../support/background_help_native'
require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch_audio'
require_relative '../../support/localization'
require_relative '../../../lib/deathmatch/audio'
module GameSurfaces; module ActionEmitter; end; end
require_relative '../../../lib/game_surfaces/deathmatch_surface'

%w[en pl].each do |language|
  GameRoomTestLocalization.use_language(language)
  h = DeathmatchClientTest::Harness.new(players: %w[Alice Bob], viewers: %w[Alice Bob],
    engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
  program = RadarProgramProbe.new
  values = GameRoomDeathmatch::Preferences.normalize('weapon_name_voice' => 'speech')
  values['keys']['weapon_select_4'] = [0x43]
  program.define_singleton_method(:deathmatch_preferences) { values }
  program.singleton_class.send(:private, :deathmatch_preferences)
  client = h.clients.fetch('Alice')
  audio = GameRoomDeathmatch::Audio.new(program, clock: -> { h.now })
  audio.load
  client.instance_variable_set(:@audio, audio)
  client.instance_variable_set(:@program, program)
  spec = GameSurfaces::DeathmatchSpec.new(game_id: 'deathmatch', header: 'Arena', players: %w[Alice Bob],
    viewer: 0, scores: [0, 0], deaths: [0, 0], finished: false, can_join: false)
  surface = GameSurfaces::DeathmatchSurface.new(spec)
  texts = []
  surface.define_singleton_method(:speak) { |text, **_options| texts << text }
  driver = DeathmatchClientTest::KeyboardDriver.new(h)
  $native_tutorial_driver = driver
  EltenAPI::KeyboardState.reset
  form = GameRoomUI::Form.new(surface.fields, quiet: true)
  form.focus
  client.attach_view(form, surface)
  press = lambda do |code|
    driver.frame(form)
    h.advance
    driver.frame(form, [[code, true, driver.state([code])], [code, false]])
    h.advance
  end
  names = -> { program.sounds.select { |asset, _, _| asset.start_with?('rtr_weapon_name_') } }
  begin
    h.advance(10)
    assert(!client.paused && client.engine.snapshot['p'][0][12] == 0, 'Initial engine is not ready with MK-14')
    texts.clear # Initial XP availability is separate from weapon readouts.
    press.call(0x43)
    assert(client.engine.snapshot['p'][0][12] == 4, 'Custom C key did not select Fists through the real client')
    expected = language == 'pl' ? 'Pięści. Nie wymaga amunicji.' : 'Fists. No ammunition required.'
    assert(texts == [expected] && names.call.empty?, "#{language} speech preference did not suppress the switch sample: #{texts.inspect}")
    assert(client.send(:local_command, 'weapon_name', 7) == false && names.call.empty?, 'Speech preference accepted a pickup sample')
    press.call(0x31)
    expected = language == 'pl' ? 'MK-14. 50 amunicja, 4 magazynki.' : 'MK-14. 50 ammunition, 4 clips.'
    assert(texts.last == expected && names.call.empty?, "#{language} firearm switch lost the weapon name and ammunition")
    values['weapon_name_voice'] = 'samples'
    client.send(:refresh_preferences)
    texts.clear
    audio.announce_weapon(7)
    audio.announce_weapon(8)
    press.call(0x43)
    playing = names.call.select { |_, _, sound| sound.playing? }.map(&:first)
    assert(client.engine.snapshot['p'][0][12] == 4 && playing == ['rtr_weapon_name_fists'] && texts.empty?,
      "#{language} remapped selection did not interrupt the current sample: #{playing.inspect} #{texts.inspect}")
    assert(names.call.none? { |asset, _, sound| asset == 'rtr_weapon_name_ak47' && sound.plays.positive? }, 'Old queued sample leaked')
    names.call.each { |_, _, sound| sound.pause }
    audio.tick
    assert(names.call.none? { |_, _, sound| sound.playing? }, 'Selection retained the old sample queue')
    press.call(0x31)
    press.call(0x35)
    assert(client.engine.snapshot['p'][0][12] == 0, 'Removed default 5 key still selects Fists')
    program.gain = 0.0
    press.call(0x43)
    expected = language == 'pl' ? 'Pięści. Nie wymaga amunicji.' : 'Fists. No ammunition required.'
    assert(texts == [expected] && names.call.none? { |_, _, sound| sound.playing? }, 'Muted custom selection did not fall back to speech')
    puts "PASS #{language}: speech/samples preference, interrupt and cleared queue, custom C selection, removed default and muted fallback"
  ensure
    h.close
  end
  assert(program.sounds.all? { |_, _, sound| sound.closed }, 'Integration client leaked audio handles')
end
GameRoomTestLocalization.use_language('en')
