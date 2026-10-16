require_relative '../../support/settings_widget'
require_relative '../../../developer/entry'
require_relative '../../../lib/deathmatch/test_progression'

module FormDriver
  attr_accessor :developer_driver
end
Form.extend(FormDriver)
class Form
  def wait; Form.developer_driver.call(self); end
end

GameRoomLocalization.boot(settings: {'interface_language' => 'en'}, host_language: 'en')
config = {'enabled' => true, 'main_level' => 50, 'seasonal_level' => 75, 'unlock_professions' => true, 'logging' => true}
values = GameRoomPreferences.defaults(EltenGameRoom::GAME_REGISTRY.ids).merge(GameRoomDeveloper::SETTINGS_KEY => config)
program = EltenGameRoom.allocate
game = GameRoomGames::Deathmatch.new
key = GameRoomDeathmatch::TestMatch::KEY
$developer_mode = false
assert(program.send(:additional_deathmatch_settings_sections, values).empty?, 'Developer editor appeared outside a table')
assert(!game.options_error(game.normalize_options(key => config.slice('main_level', 'seasonal_level', 'unlock_professions'))), 'Ordinary client rejected a test table')
$developer_mode = true
assert(program.send(:additional_deathmatch_settings_sections, values).empty?, 'ELTEN dev mode bypassed the table requirement')
assert(!program.respond_to?(:additional_settings_sections, true), 'Obsolete global settings hook retained')
Form.developer_driver = lambda do |form|
  assert(form.fields.first.options == ['General', 'Lobby messages', 'Notification settings', 'Sounds', 'Widget'], 'Developer leaked into Power Games settings')
  form.cancel_button.trigger(:press)
end
GameRoomScreens::Settings.new(values, games: [], table_watch_available: false).wait
test_options = game.normalize_options(key => GameRoomDeveloper.table_profile(values))
assert(!game.private_table_required?(test_options), 'Test table forced privacy')
assert(!game.options_error(test_options), 'Valid test profile rejected')
assert(game.options_error(game.normalize_options(key => {'main_level' => 999999})), 'Malformed test profile accepted')

def settings_trial(values, save:, reset: false)
  panel = GameRoomDeveloper::SettingsSection.new(values)
  Form.developer_driver = lambda do |form|
    categories = form.fields.first
    assert(categories.options == ['General', 'Sound', 'Key configuration', 'Character voices', 'Advanced options', 'Developer'], 'Deathmatch categories changed')
    assert(panel.fields.all? { |field| form.hidden_controls.include?(field) }, 'Developer fields visible in General')
    categories.index = 5
    categories.trigger(:move)
    assert(panel.fields.none? { |field| form.hidden_controls.include?(field) }, 'Developer fields still hidden')
    assert(panel.fields.length == 5, 'Obsolete test/logging switches remain')
    panel.fields[0].index = 74
    panel.fields[1].index = 99
    panel.fields[3].trigger(:press) if reset
    (save ? form.accept_button : form.cancel_button).trigger(:press)
  end
  GameRoomDeathmatch::Settings.new(nil, hrtf: true, program: Object.new, additional_sections: [panel]).wait
end
assert(settings_trial(values, save: false).nil? && config['main_level'] == 50, 'Cancel mutated preferences')
updated = settings_trial(values, save: true)
assert(updated[:additional_settings][GameRoomDeveloper::SETTINGS_KEY].values_at('main_level', 'seasonal_level') == [75, 100], 'Level controls not saved')
reset = settings_trial(values, save: true, reset: true)
assert(reset[:additional_settings][GameRoomDeveloper::SETTINGS_KEY].values_at('main_level', 'seasonal_level', 'unlock_professions') == [1, 1, false], 'Reset did not clear staged test profile')
assert(config['main_level'] == 50, 'Reset mutated the opening snapshot')

base = Class.new do
  def self.normalized_settings; @values; end
  def self.values=(values); @values = values; end
  def default_table_name; "Alice's table"; end
  def create_configured_table(game, configuration); [game.id, configuration]; end
  def additional_deathmatch_settings_sections(_); []; end
  def check_deathmatch_access; :not_configured; end
  def alert(_text); end
end
base.prepend(GameRoomDeathmatch::TestMatchProgram)
base.prepend(GameRoomDeveloper::ProgramSettings)
# Isolate the UI worker boundary, not the table policy being tested.
base.class_eval { define_method(:run_network_task) { |*_args, &operation| operation.call } }
base.define_singleton_method(:deathmatch_progression_app) { nil }
base.values = values
configuration = {game_options: game.normalize_options({}), private_table: false}
result = base.new.create_configured_table(game, configuration).last
assert(!result[:private_table] && result[:game_options][key]['main_level'] == 50, 'New test table changed privacy or lost profile')
assert(!configuration[:game_options].key?(key) && !configuration[:private_table], 'Original table configuration mutated')
$developer_mode = false
assert(base.new.create_configured_table(game, configuration).last[:game_options][key]['main_level'] == 50, 'ELTEN mode changed the shared test profile')
$developer_mode = true
ordinary = Struct.new(:id).new('uno')
assert(base.new.create_configured_table(ordinary, configuration).last.equal?(configuration), 'Test tools changed another game')

clock = -> { Time.utc(2026, 10, 9, 12).to_i }
simulation = GameRoomDeathmatch::TestProgression.new(test_options[key], clock: clock)
profile = simulation.profile('alice')
assert(profile[:main][:level] == 50 && profile[:seasonal][:level] == 75 && profile[:profession_level] == 1000, 'Simulated levels/unlock differ')
p = GameRoomDeathmatch::Progression
row = {'developer_test' => true, 'event_key' => p.event_key('test', 1, 'alice', 'kill'), 'account' => 'alice',
  'day' => '2026-10-09', 'season' => '2026-autumn', 'kind' => 'kill',
  'payload' => JSON.generate(base: 8 * p::SCALE, private: true, bots: false, humans: 2, victim: 'bob')}
before = profile[:total]
2.times { assert(simulation.record([row]), 'Test reward refused') }
assert(simulation.profile('alice')[:total] == before + 4 * p::SCALE, 'Test XP not counted or counted twice')
real = GameRoomDeathmatch::ProgressionService.allocate
begin
  real.record([row])
  raise 'Real XP service accepted a test reward'
rescue ArgumentError => error
  assert(error.message.include?('Developer rewards'), 'Wrong rejection')
end
$developer_mode = false
assert(simulation.profile('alice') && simulation.unlock_professions? && simulation.record([row]), 'Shared test profile depended on local developer mode')
puts 'PASS optional editor, categories, save/cancel/reset, public test table, isolated XP and server-write rejection'
