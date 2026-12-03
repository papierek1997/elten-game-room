require_relative '../support/table_watch_runtime'
require_relative '../support/server_table_access'

class Form
  class << self; attr_accessor :account_settings_driver; end
  def wait; Form.account_settings_driver.call(self); end
end
GameRoomLocalization.boot(settings: {}, host_language: 'en')
stored = GameRoomPreferences.normalize(EltenGameRoom::DEFAULT_SETTINGS, EltenGameRoom::GAME_REGISTRY.ids).merge('display_name'=>'Old Name')
app = EltenGameRoom.allocate
app.instance_variable_set(:@server_tables, GameRoomTest::ServerTableAccess.new(:unavailable))
notices = []
app.define_singleton_method(:game_room_settings) { |**_| Marshal.load(Marshal.dump(stored)) }
app.define_singleton_method(:update_json) do |_, default:, &operation|
  stored = operation.call(Marshal.load(Marshal.dump(stored)))
end
app.define_singleton_method(:run_network_task) { |*| raise 'Saving local settings attempted a profile publication' }
app.define_singleton_method(:alert) { |message| notices << message }
music = Object.new
music.define_singleton_method(:update) { |**_| }
music.define_singleton_method(:enter) { }
music.define_singleton_method(:leave) { }
app.define_singleton_method(:background_music) { music }
EltenGameRoom.define_singleton_method(:contacts_settings_changed) { |_| }
Form.account_settings_driver = ->(form) { form.accept_button.trigger(:press) }
app.send(:show_settings)
assert(!stored.key?('display_name'), 'The real save flow retained the old persisted alias')
assert(notices == ['Settings saved.'], 'Saving retained profile-specific feedback')
puts 'PASS real settings Save removes an old persisted alias without any profile RPC'

# The result worker and the widget can commit while the general dialog is open.
# Exercise the dialog's real Save path, editing one level but not the other.
stored['darts'] = {'unlocked_account'=>'alice', 'unlocked_difficulty'=>'hard'}
Form.account_settings_driver = lambda do |form|
  stored['darts']['unlocked_difficulty'] = 'expert'
  stored['invitation_notifications'] = 'nobody'
  stored.fetch('sound_volumes')['chat'] = 30
  stored.fetch('sound_volumes')['game'] = 0
  stored['game_sounds'] = false
  form.game_room_volume_writer.call('game', 70)
  form.accept_button.trigger(:press)
end
app.send(:show_settings)
assert(stored.dig('darts','unlocked_difficulty')=='expert', 'General Settings rewound a confirmed Darts unlock')
assert(stored['invitation_notifications']=='nobody', 'General Settings reverted an untouched invitation policy')
assert(stored.fetch('sound_volumes').values_at('game','chat')==[70,30],
  'General Settings did not combine the edited game volume with the independent chat volume')
assert(stored['game_sounds']==true, 'The saved sound switch contradicts the final game volume')
puts 'PASS general settings commit only the fields edited by this dialog'
