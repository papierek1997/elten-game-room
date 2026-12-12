require_relative '../../support/room_interface'
require_relative '../../../lib/mania_pisania/client'

class TypingPreflightProgram < EltenGameRoom
  def self.statistics_service; nil; end
  attr_reader :log
  attr_accessor :library, :limits
  def initialize
    @log, @library = [], {}
    @ordinary_tournament_services = {match:self}
    @games, @lobby = self, self
    @limits = {'max_stack_entry_bytes'=>16_384, 'max_stack_entries'=>4096}
  end
  def read_json(_path, default:); @library; end
  def run_network_task(_title); yield; end
  def game_local_services; {transport:self}; end
  def game_action_limits(_table); @limits; end
  def start_parameters(_row, **); @log << :intent; {}; end
  def start_session(**); @log << :started; true; end
  def set_game_active(*); end
  def record_statistics_start(*); end
  def alert(message); @log << message; end
end

app = TypingPreflightProgram.new
game = GameRoomGames::ManiaPisania.new
item = {'text'=>'word ' * 600, 'title'=>'Example'}
id = "local:#{Digest::SHA256.hexdigest(item['text'])}"
options = game.table_creation_options({'variant'=>'free', 'text'=>'local'}.merge(
  GameRoomTyping::TextSelection.describe(id, item)))
room = Struct.new(:members).new(%w[Alice Bob])
call = lambda do
  app.log.clear
  app.send(:start_prepared_game, {'__id'=>71, 'owner'=>'Alice'}, game:game, participants:room.members,
    options:options, state:Struct.new(:ignored){ def session_id(_); nil; end }.new, refreshed_room:room)
  app.log.dup
end
absent = call.call
app.library = {'texts'=>{id=>item}}
valid = call.call
app.limits['max_stack_entries'] = 7
full = call.call
room.members = ['Alice']
solo = call.call
assert(valid == [:intent, :started] && solo == valid, 'A verified book was not playable')
assert(absent.size == 1 && absent.first.is_a?(String) && full.size == 1 && full.first.is_a?(String),
  "Unusable text reached the tournament intent: missing=#{absent.inspect}, too large=#{full.inspect}")
puts 'PASS Typing: failed local validation before tournament intent, multiplayer transfer capacity and private solo'
