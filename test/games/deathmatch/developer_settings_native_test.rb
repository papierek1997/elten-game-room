require_relative '../../support/deathmatch_settings'

class Program
  def self.server_app(**options); @server_app_uuid = options.fetch(:uuid); end
  def self.server_app_uuid; @server_app_uuid; end
  def self.app_runtime; nil; end
end
require_relative '../../../__app'
require_relative '../../../developer/entry'

class DeveloperSettingsProgram < EltenGameRoom
  attr_reader :writes, :stored, :table_profile
  attr_accessor :fail_save

  def initialize(values)
    @stored, @writes = Marshal.load(Marshal.dump(values)), 0
    @table_profile = @stored.fetch(GameRoomDeveloper::SETTINGS_KEY).dup
  end

  def read_json(*_args, **_options); Marshal.load(Marshal.dump(@stored)); end

  def update_json(*_args, **_options)
    raise IOError, 'disk unavailable' if @fail_save
    @stored = yield(Marshal.load(Marshal.dump(@stored)))
    @writes += 1
  end

  # Native controls and local persistence boundary. The real repository/CAS,
  # ownership and lifecycle gates are exercised by developer_table_settings_test.
  def additional_deathmatch_settings_sections(settings)
    [GameRoomDeveloper::SettingsSection.new(settings.merge(GameRoomDeveloper::SETTINGS_KEY => @table_profile),
      apply: ->(values) { @table_profile = values; true })]
  end
end

def driver
  EltenAPI::KeyboardState.reset
  $native_tutorial_driver = DeathmatchSettingsDriver.new
end

def edit_developer(input, action: :save)
  5.times { input.key(0x28) }
  input.key(0x09) do |form|
    assert(form.fields.first.options == ['General', 'Sound', 'Key configuration', 'Character voices', 'Advanced options', 'Developer'], 'Developer is not the last Deathmatch category')
  end
  input.key(0x28) do |form|
    assert(form.fields[form.index].header == 'Test main level', 'Level control is out of order')
  end
  input.key(nil) do |form|
    assert(form.fields[form.index].index == 49, 'Saved level was not loaded or arrow did not change it')
    if action == :reset
      form.fields.find { |field| field.is_a?(Button) && field.label == 'Reset test levels and XP for the next match' }.press
    end
    if action == :cancel
      form.cancel_button.press
    else
      form.accept_button.press
    end
  end
end

$developer_mode = true
key = GameRoomDeveloper::SETTINGS_KEY
config = {'enabled' => true, 'main_level' => 49, 'seasonal_level' => 75, 'unlock_professions' => true, 'logging' => true}
program = DeveloperSettingsProgram.new(key => config, 'deathmatch' => {'echo' => false}, 'widget_enabled' => false)

input = driver
edit_developer(input, action: :cancel)
program.send(:show_deathmatch_settings)
input.finish
assert(program.writes.zero? && program.stored[key] == config, 'Cancel changed the stored developer profile')

input = driver
edit_developer(input)
program.send(:show_deathmatch_settings)
input.finish
assert(program.writes == 1 && program.stored[key]['main_level'] == 50, 'Developer preferences were not saved once')
assert(program.table_profile['main_level'] == 50, 'Save omitted the current-table apply callback')
assert(!program.stored['deathmatch']['echo'] && !program.stored['widget_enabled'], 'Save changed unrelated preferences')
assert(DeveloperSettingsProgram.normalized_settings[key]['main_level'] == 50, 'New-table configuration sees stale developer preferences')

# A failed atomic save cannot publish staged test options to the live cache.
program.fail_save = true
input = driver
input.key(0x23).key(0x09).key(0x20).key(nil) { |form| form.accept_button.press }
begin
  program.send(:show_deathmatch_settings)
  raise 'Failed save was swallowed'
rescue IOError
end
input.finish
assert(program.stored[key]['main_level'] == 50 && DeveloperSettingsProgram.normalized_settings[key]['main_level'] == 50, 'Failed save changed test profile')
program.fail_save = false

# Reset is staged like any other setting; it does not touch a running match.
input = driver
input.key(0x23).key(nil) do |form|
  form.fields.find { |field| field.is_a?(Button) && field.label == 'Reset test levels and XP for the next match' }.press
  form.accept_button.press
end
program.send(:show_deathmatch_settings)
input.finish
assert(program.writes == 2 && program.stored[key].values_at('main_level', 'seasonal_level', 'unlock_professions') == [1, 1, false], 'Reset did not save its staged values')

$developer_mode = false
input = driver
input.key(nil) do |form|
  assert(form.fields.first.options.last == 'Developer', 'Explicit tools edition requires ELTEN developer mode')
  form.accept_button.press
end
snapshot = Marshal.load(Marshal.dump(program.stored[key]))
program.send(:show_deathmatch_settings)
input.finish
assert(program.stored[key] == snapshot, 'Unedited developer preferences were overwritten')
puts 'PASS native Deathmatch developer category, Tab order, saved values, Cancel, atomic failure, Reset and mode boundary'

old_values = {'turn_step' => 1, 'turn_start_speed' => 45, 'turn_max_speed' => 459, 'turn_ramp' => 0.5, 'echo' => false}
program = DeveloperSettingsProgram.new(key => config, 'deathmatch' => old_values)
# These two fixtures replace the stored profile outside the running program.
# Use the normal reload boundary so neither assertion sees the previous visit.
program.send(:game_room_settings, reload: true)
assert(program.stored['deathmatch'] == old_values, 'The fixture lost the original turning values')
assert(program.send(:deathmatch_preferences).slice(*GameRoomDeathmatch::TurnSettings::DEFAULTS.keys) ==
  GameRoomDeathmatch::TurnSettings::DEFAULTS, 'Previous experimental turn defaults were not replaced')
assert(!program.send(:deathmatch_preferences)['echo'], 'Turning migration changed audio preferences')
new_values = old_values.merge('turn_hold_delay_ms' => 35)
program = DeveloperSettingsProgram.new(key => config, 'deathmatch' => new_values)
program.send(:game_room_settings, reload: true)
assert(program.send(:deathmatch_preferences).slice(*new_values.keys) == new_values, 'Saved custom turning settings were overwritten again')
