ENV['ELTEN_TEST_NATIVE_UI'] = '1'
require_relative '../../support/binary_rules_load'
require_relative '../../support/deathmatch_settings'
Object.send(:remove_method, :speak)

class MatchLogSettingsProgram < EltenGameRoom
  attr_reader :contents
  def initialize; @contents = '{}'; end
  def read_json(_path, default:); JSON.parse(@contents); end
  def update_json(path, default:)
    @contents = JSON.generate(yield read_json(path, default: default))
  end
end

%w[en pl ru].each do |language|
  GameRoomTestLocalization.use_language(language)
  program = MatchLogSettingsProgram.new
  assert(program.send(:deathmatch_preferences)['match_log'] == false, 'Logging must be opt-in')
  EltenAPI::KeyboardState.reset
  SpeechOutput.reset
  input = $native_tutorial_driver = DeathmatchSettingsDriver.new
  input.key(0x09).key(0x09).key(0x20) do |form|
    field = form.fields[18]
    expected = language == 'pl' ? 'Dziennik meczu (beta)' : 'Match log (beta)'
    assert(form.index == 18 && field.label == expected && !field.checked, 'Native log checkbox/default/label differs')
    assert(field.label.encoding == Encoding::UTF_8, 'Binary-source checkbox label is not UTF-8')
    assert(SpeechOutput.queue.any? { |text| text.include?(expected) }, 'Checkbox label was not spoken on focus')
  end
  input.key(0x09).key(0x0D) { |form| assert(form.index == 19 && form.fields[18].checked, 'Checkbox is not followed by Save') }
  program.send(:show_deathmatch_settings)
  input.finish
  assert(JSON.parse(program.contents).dig('deathmatch', 'match_log') == true, 'Save did not persist the log preference')
  input = $native_tutorial_driver = DeathmatchSettingsDriver.new
  input.key(0x09).key(0x09).key(0x20) { |form| assert(form.fields[18].checked, 'Reopen lost the saved checkbox state') }
  input.key(0x1B)
  program.send(:show_deathmatch_settings)
  input.finish
  assert(program.send(:deathmatch_preferences)['match_log'], 'Escape committed a log setting change')
  assert(MatchLogSettingsProgram.new.send(:deathmatch_preferences)['match_log'] == false, 'Setting leaked to a fresh program')
end
puts 'PASS binary EN/PL/RU native log setting, default OFF, focus speech, toggle, persistence and cancel'

require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch_match_log'
GameRoomTestLocalization.use_language('en')
h = DeathmatchClientTest::Harness.new(viewers: ['Alice'],
  engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
begin
  program = MatchLogSettingsProgram.new
  program.update_json('settings.json', default: {}) { {'deathmatch' => {'match_log' => true}} }
  preferences = program.send(:deathmatch_preferences)
  client = h.clients.fetch('Alice')
  client.instance_variable_set(:@program, program)
  storage = DeathmatchMatchLogTest::Storage.new
  recorder = DeathmatchMatchLogTest.recorder(storage, clock: -> { h.now })
  client.instance_variable_set(:@match_log, recorder)
  client.send(:refresh_match_log_setting)
  events = []
  client.before_wait(DeathmatchMatchLogTest.replay(events), 'Alice')
  engine = client.engine
  kill = lambda do |sequence|
    engine.players.each { |player| player.health, player.shield_left = 100, 0 }
    engine.send(:damage, 0, 1, 100)
    events << DeathmatchMatchLogTest.event('dm_kill', "#{sequence}:0:1", sequence)
  end
  kill.call(1)
  client.before_wait(DeathmatchMatchLogTest.replay(events), 'Alice')
  EltenAPI::KeyboardState.reset
  SpeechOutput.reset
  input = $native_tutorial_driver = DeathmatchSettingsDriver.new
  input.advance = -> { h.now += 0.04 }
  input.key(nil) do |form|
    assert(form.fields[18].checked, 'Ctrl+P lost the enabled match log setting')
    kill.call(2)
  end
  input.key(0x0D)
  client.show_settings
  input.finish
  assert(program.send(:deathmatch_preferences) == preferences, 'Enter without changes altered preferences')
  assert(client.engine.equal?(engine) && client.instance_variable_get(:@match_log).equal?(recorder),
    'Native unchanged settings replaced engine or recorder')
  assert(recorder.instance_variable_get(:@pending).key?(2), 'Native settings save cleared uncommitted host evidence')
  client.before_wait(DeathmatchMatchLogTest.replay(events), 'Alice')
  kill.call(3)
  client.before_wait(DeathmatchMatchLogTest.replay(events), 'Alice')
  client.close
  assert(storage.documents.none? { |document| document.dig('header', 'flush_reason') == 'disabled' },
    'Native unchanged settings disabled logging')
  assert(!storage.last.dig('coverage', 'replay_changed') && storage.last['events'].length == 3 &&
    storage.last['events'].all? { |row| row['host'] && row['observed_seconds'] },
    'Native Enter lost evidence before, during or after the settings dialog')
ensure
  h.close
end
puts 'PASS native unchanged Enter save preserves engine, recorder and pending/live evidence before, during and after Ctrl+P'
