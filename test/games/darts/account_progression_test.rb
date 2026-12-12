require_relative '../../support/ui'
require_relative '../../../games/darts'
require_relative '../../../lib/darts/rankings/screen'
require_relative '../../../lib/darts/settings'

class CheckBox < FakeControl
  attr_accessor :checked
  def initialize(_, checked: false); super(); @checked = checked; end
end unless defined?(CheckBox)

def assert(value, message); raise message unless value; end

module Session
  class << self
    attr_accessor :review_account, :token
    def name; review_account; end
  end
end

class DartsAccountPreferencesProgram
  class << self
    attr_accessor :settings
    def darts_rankings_service; Struct.new(:highest_unlocked_difficulty).new('hard'); end
  end
  self.settings = {'darts'=>{}}
  def game_room_settings; self.class.settings; end
  def update_game_room_settings; yield self.class.settings; end
end

# Load the actual application accessors, not a copied cache implementation.
path = File.expand_path('../../../__app.rb', __dir__)
source = File.read(path, encoding: 'UTF-8')
%w[darts_preferences remember_darts_unlock show_darts_settings save_personal_game_settings].each do |name|
  fragment = source[/^  def #{name}(?:\([^\n]*\))?\r?\n.*?^  end\b/m]
  raise "Application method boundary missing: #{name}" unless fragment
  DartsAccountPreferencesProgram.class_eval(fragment, path)
end

game, program = GameRoomGames::Darts.new, DartsAccountPreferencesProgram.new
choices = -> { game.personal_option_editor_definitions(program, {}, creating_table:true)
  .find { |definition| definition.key == 'difficulty' }.choices.map(&:value) }
Session.review_account = 'Alice'
assert(program.remember_darts_unlock('legendary'), 'Alice could not retain a confirmed unlock')
assert(choices.call.last == 'legendary', 'the owner cannot use the local unlock')
Session.review_account = 'Bob'
assert(choices.call == %w[easy normal hard], 'changing account leaked the previous account unlock')
screen = GameRoomDartsRankings::Screen.new(program:program, game:game,
  service:DartsAccountPreferencesProgram.darts_rankings_service)
assert(screen.send(:difficulty_choices).map(&:first) == %w[easy normal hard progressive],
  'the ranking browser leaked the previous account unlock')
assert(!program.remember_darts_unlock('legendary', account:'Alice'),
  'late Alice feedback was retained for Bob')
Session.review_account = 'aLiCe'
assert(choices.call.last == 'legendary', 'returning to the same account lost its retained unlock')
stored = DartsAccountPreferencesProgram.settings.fetch('darts')
assert(stored.fetch('unlocked_account') == 'alice', 'local progression has no canonical account owner')
assert(GameRoomDarts::Preferences.for_account({'unlocked_difficulty'=>'legendary'}, 'Alice')
  .fetch('unlocked_difficulty') == 'hard', 'an unowned legacy cache granted an account unlock')
assert(GameRoomDarts::Preferences.normalize('unlocked_account'=>'x' * 65)['unlocked_account'] == '',
  'an invalid account identity entered the progression cache')

shared = stored.merge('public_rankings'=>true, 'private_records_in_history'=>true, 'sharing_account'=>'alice')
assert(GameRoomDarts::Preferences.for_account(shared, 'ALICE')['public_rankings'], 'Same-account consent was lost')
[shared, shared.reject { |key, _| key == 'sharing_account' }].each do |raw|
  other = GameRoomDarts::Preferences.for_account(raw, 'Bob')
  assert(!other['public_rankings'] && !other['private_records_in_history'], 'A different account inherited publication or private history')
end
DartsAccountPreferencesProgram.settings = {'darts'=>shared}
Session.review_account = 'Bob'
assert(program.remember_darts_unlock('expert'), 'Bob could not update his own level')
assert(!program.darts_preferences['public_rankings'], 'Unlocking a level transferred publication consent')
Session.review_account = 'Alice'
assert(program.darts_preferences['public_rankings'], 'Another player unlocking a level erased the original consent')

# The result worker can deliver progression while a different application
# instance has its Settings form open. Neither operation owns the other's fields.
DartsAccountPreferencesProgram.settings = {'darts'=>{}}
editor, worker = 2.times.map { DartsAccountPreferencesProgram.new }
save = true
original_wait = Form.instance_method(:wait)
Form.send(:define_method, :wait) do
  assert(worker.remember_darts_unlock('expert'), 'the independent result did not arrive')
  fields.fetch(2).index = 2
  (save ? accept_button : cancel_button).trigger(:press)
end
begin
  [true, false].each do |accept|
    save = accept
    DartsAccountPreferencesProgram.settings = {'darts'=>{}}
    editor, worker = 2.times.map { DartsAccountPreferencesProgram.new }
    worker.darts_preferences
    editor.show_darts_settings
    [DartsAccountPreferencesProgram.settings.fetch('darts'), editor.darts_preferences, worker.darts_preferences].each do |values|
      assert(values['unlocked_account']=='alice' && values['unlocked_difficulty']=='expert',
        'closing settings reverted the level just earned on this account')
      assert(values['locator_sound']==(save ? 'bright' : 'round'), 'settings and progression used different preference snapshots')
    end
  end
ensure
  Form.send(:define_method, :wait, original_wait)
end
puts 'PASS Darts progression: actual application cache, account switch/return and late feedback isolation'
