require_relative '../../support/ui'
require_relative '../../support/native_tasks'
require_relative '../../../lib/darts/rankings/screen'

module Session
  def self.name; 'Alice'; end
  class << self; attr_accessor :token; end
end
Session.token = 'first'

def assert(value, message); raise message unless value; end
def _(text); text; end
def loop_update(*); Thread.pass; end
def alert(message); raise "Unexpected ranking failure dialog: #{message}"; end

received = nil
store = Object.new
store.define_singleton_method(:ranking) do |**options|
  received = options[:cancellation_token]
  received&.cancel
  raise EltenAPI::Tasks::Cancelled, 'Cancelled test ranking read'
end
service = Struct.new(:store, :highest_unlocked_difficulty).new(store, 'hard')
game = Object.new
game.define_singleton_method(:difficulty_label) { |value| value.capitalize }
screen = GameRoomDartsRankings::Screen.new(program:Object.new, game:game, service:service)
screen.send(:show_ranking, 'normal', 'triple')
assert(received.is_a?(EltenAPI::Tasks::CancellationToken), 'The ranking read did not receive the native task cancellation token')
assert(received.cancelled?, 'The native ranking task did not preserve cancellation')

class TableBox
  class << self; attr_accessor :opened; end
  def initialize(*, **)
    self.class.opened = true
    raise 'A later login received results from an earlier request'
  end
end
store.define_singleton_method(:ranking) do |**_options|
  Session.token = 'new-login'
  []
end
screen.send(:show_ranking, 'normal', 'triple')
assert(!TableBox.opened && !screen.send(:current?), 'A later login could still use the old ranking form')

program = Object.new
program.define_singleton_method(:darts_preferences) do
  {'locator_sound'=>'round', 'public_rankings'=>false, 'unlocked_difficulty'=>'expert', 'unlocked_account'=>'Alice'}
end
program.singleton_class.send(:private, :darts_preferences)
game = Object.new
game.define_singleton_method(:difficulty_label) { |value| value.capitalize }
progress_service = Struct.new(:highest_unlocked_difficulty).new('master')
choices = GameRoomDartsRankings::Screen.new(program:program, game:game, service:progress_service)
  .send(:difficulty_choices).map(&:first)
assert(choices == %w[easy normal hard expert master progressive],
  'ranking navigation exposed a locked difficulty or hid an account unlock')
GameRoomLocalization.boot(settings: {'interface_language'=>'pl'}, host_language: 'pl')
assert(GameRoomDartsRankings::TimeText.short(6_330) == '6,33 s',
  'ranking time still looks like thousands of seconds in a decimal-comma language')
GameRoomLocalization.boot(settings: {'interface_language'=>'en'}, host_language: 'en')
puts 'PASS Darts ranking screen: native task cancellation reaches the store without a failure dialog'
