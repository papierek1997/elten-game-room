require_relative "../support/ui"

class Program
  def self.server_app(**_options); end
  def self.app_runtime; nil; end
end
module Session
  def self.name; @name || 'Alice'; end
  def self.token; @token || 'first session'; end
  def self.swap_login(same_name)
    @name = same_name ? 'Alice' : 'Bob'
    @token = 'another session'
  end
  def self.reset; @name = @token = nil; end
end
class CheckBox < FakeControl
  attr_accessor :checked
  attr_reader :label
  def initialize(label, checked: false)
    super()
    @label, @checked = label, checked
  end
end
class Form
  class << self; attr_accessor :settings_access_driver; end
  def wait; Form.settings_access_driver.call(self); end
  def resume; end
end
class FormTimer
  def initialize(*_args, **_kwargs, &block); @callback = block; end
  def update; @callback.call; end
end

require_relative "../../__app"

def assert(condition, message)
  raise message unless condition
end

GameRoomLocalization.boot(settings: { 'interface_language' => 'en' }, host_language: 'en')
provider = Struct.new(:available?).new(false)
def provider.stamp_required?; false; end
stored = GameRoomPreferences.defaults(EltenGameRoom::GAME_REGISTRY.ids).merge('sentinel' => 'keep')
repository = Object.new
reads, writes, cache_updates, notices, local_writes, tasks = [], [], [], [], [], []
loaded, save_result, mode = ['uno'], ['makao'], :load_failure
repository.define_singleton_method(:load) { |user| reads << user; loaded }
repository.define_singleton_method(:save) { |user, games| writes << [user, games]; save_result }
EltenGameRoom.define_singleton_method(:table_watch_repository) { |_login| repository }
EltenGameRoom.define_singleton_method(:table_watch_set_games) { |games| cache_updates << games }
EltenGameRoom.define_singleton_method(:table_watch_start) do |refresh:|
  raise 'Settings must explicitly refresh' unless refresh
  reads << 'Alice'
  cache_updates << loaded unless mode == :load_failure
end
EltenGameRoom.define_singleton_method(:table_watch_preferences_snapshot) do
  { state: mode == :load_failure ? :unavailable : :ready, games: loaded }
end
EltenGameRoom.define_singleton_method(:contacts_settings_changed) { |_settings| }

app = EltenGameRoom.allocate
app.instance_variable_set(:@server_tables, provider)
app.define_singleton_method(:game_room_settings) { |**_options| Marshal.load(Marshal.dump(stored)) }
app.define_singleton_method(:run_network_task) do |title, **_options, &operation|
  tasks << title
  next nil if mode == :load_failure && title == 'Loading notification settings'
  next nil if mode == :save_failure && title == 'Saving notification settings'
  Session.swap_login(true) if mode == :relogin_before_request
  result = operation.call
  Session.swap_login(false) if mode == :switch_before_cache
  result
end
app.define_singleton_method(:alert) { |message| notices << message }
disk_error = nil
app.define_singleton_method(:update_json) do |path, default:, &operation|
  raise 'Unexpected local destination' unless path == 'settings.json'
  candidate = operation.call(Marshal.load(Marshal.dump(stored)))
  raise disk_error if disk_error
  stored = candidate
  local_writes << Marshal.load(Marshal.dump(stored))
end

opened = 0
available = false
cancel = false
select_games = nil
select_language = nil
Form.settings_access_driver = lambda do |form|
  opened += 1
  form.instance_variable_get(:@timers).to_a.each(&:update)
  sections = form.fields.first
  assert(sections.options.length == 5, 'Some local settings categories disappeared')
  sections.options.each_index do |index|
    sections.index = index
    sections.trigger(:move)
    assert((form.fields - form.hidden_controls).size > 3, 'A settings category is empty')
  end
  sections.index = 2
  sections.trigger(:move)
  controls = form.fields - form.hidden_controls
  watched = controls.find { |control| control.header.to_s.start_with?('Notify me about games on public tables') }
  assert(watched, 'Missing subscriptions field or explanation')
  if available
    assert(watched.is_a?(ListBox), 'Available subscriptions cannot be edited')
    if select_games
      offset = GameRoomScreens::GameList::ACTION_ROWS
      watched.deselect_multiselection_indices(watched.game_indices.map { |index| index + offset })
      ids = EltenGameRoom::GAME_REGISTRY.ids
      watched.select_multiselection_indices(select_games.map { |id| ids.index(id) + offset })
    end
  else
    assert(watched.is_a?(EditBox) && watched.flags & EditBox::Flags::ReadOnly != 0,
      'Unavailable subscriptions look editable')
    assert(watched.text.downcase.include?('other settings'), 'No explanation of partial availability')
  end
  controls.find { |control| control.header == 'Show invitation notifications from' }.index = 1
  if select_language
    primary = form.fields.find { |control| control.header == 'Primary interface language' }
    primary.index = GameRoomLocalization.available_languages.index { |language| language[:id] == select_language }
    primary.trigger(:move)
  end
  form.fields.find { |control| control.header == 'Game sounds' }.index = 35
  form.fields.find { |control| control.is_a?(CheckBox) && control.label == 'Read table messages outside the table window' }.checked = false
  Session.swap_login(false) if mode == :switch_before_accept
  cancel ? form.cancel_button.trigger(:press) : form.accept_button.trigger(:press)
end

app.send(:show_settings)
assert(opened == 1, 'Denied tables prevent opening the local settings dialog')
assert(tasks.empty? && reads.empty? && writes.empty?, 'Known table denial still causes server operations')
assert(cache_updates.empty?, 'Unknown subscriptions replaced the in-memory subscription selection')
assert(stored['sound_volumes']['game'] == 35 && !stored['background_table_speech'] &&
  stored['invitation_notifications'] == 'contacts' && stored['sentinel'] == 'keep', 'Local settings were not saved')
assert(!stored.key?('table_watch_games'), 'Unavailable server preferences were copied into local settings')

cancel = true
before = Marshal.dump(stored)
app.send(:show_settings)
assert(local_writes.size == 1 && before == Marshal.dump(stored), 'Cancel saved settings')
cancel = false

provider[0], mode = true, :load_failure
app.send(:show_settings)
assert(opened == 3 && local_writes.size == 2, 'Read failure/cancellation blocks local settings')
assert(cache_updates.empty? && writes.empty?, 'Failed read cleared or overwrote subscriptions')

mode, available, loaded = :normal, true, []
select_games = ['makao']
app.send(:show_settings)
assert(writes.last == ['Alice', ['makao']] && cache_updates.last == ['makao'], 'Successful first subscription was not saved')

loaded, select_games, mode = ['uno'], ['makao'], :save_failure
app.send(:show_settings)
assert(local_writes.size == 4 && cache_updates.last == ['uno'], 'Failed server save blocked locals or claimed unconfirmed preferences')
assert(notices.last.start_with?('Local settings saved.') && notices.last.include?('could not be saved'), 'Partial save was reported as complete success')

mode, select_games = :normal, nil
app.send(:show_settings)
assert(opened == 6 && local_writes.size == 5 && cache_updates.last == ['uno'], 'Access did not recover on a later opening')
assert(writes.size == 1, 'An unchanged or inaccessible selection triggered an unwanted server write')
mode, select_games, select_language = :save_failure, ['makao'], 'pl'
app.send(:show_settings)
assert(stored['interface_language'] == 'pl' && notices.last.include?('could not be saved.') &&
  notices.last.include?('Close ELTEN completely and start it again') &&
  notices.last.include?('Restarting with F12 does not reload Power Games.'),
  'Partial server save lost the language choice or its complete restart instructions')
select_language = 'en'
disk_error = Errno::ENOSPC
original = Marshal.dump(stored)
effects = []
EltenGameRoom.define_singleton_method(:contacts_settings_changed) { |_| effects << :contacts }
[
  [:normal, ['uno'], 'Local settings could not be saved.', nil],
  [:normal, ['makao'], 'Local settings could not be saved. New-table notification subscriptions were saved.', ['makao']],
  [:save_failure, ['makao'], 'Local settings could not be saved. New-table notification subscriptions could not be saved.', nil]
].each do |remote, changed, expected, confirmed|
  mode, select_games = remote, changed
  previous = writes.size
  count = notices.size
  app.send(:show_settings)
  assert(notices.drop(count) == [expected] && Marshal.dump(stored) == original && effects.empty?,
    'Local failure was silent, changed the running preferences or requested a language restart')
  assert(writes.drop(previous) == (confirmed ? [['Alice', confirmed]] : []), 'Attempted an extra subscription change on local failure')
  assert(cache_updates.last == (confirmed || loaded), 'Lost the confirmed notification subscription status')
end
disk_error = nil
mode, select_games = :normal, ['uno']
app.send(:show_settings)
assert(stored['interface_language'] == 'en' && effects == [:contacts] && notices.last.start_with?('Settings saved.'),
  'Local settings did not recover once the disk became writable')
puts 'Settings: restricted/read failure/cancel/recovery, all local categories, no subscription loss and partial save: OK'

select_games = ['makao']
failures = []
[:switch_before_accept, :relogin_before_request, :switch_before_cache].each do |stage|
  mode = stage
  writes.clear; cache_updates.clear; local_writes.clear; notices.clear
  app.send(:show_settings)
  expected = stage == :switch_before_cache ? [['Alice', ['makao']]] : []
  failures << stage unless writes == expected && cache_updates == [['uno']] && local_writes.empty? && notices.empty?
ensure
  Session.reset
end
assert(failures.empty?, "Settings from an earlier login escaped: #{failures.inspect}")
