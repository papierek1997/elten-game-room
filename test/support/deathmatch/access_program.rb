require_relative '../settings_widget'
require EltenTestHost.file('src/eltenlink/error.rb')
require_relative '../../../lib/deathmatch/test_match_program'

class AccessProgram
  class << self
    attr_accessor :deathmatch_progression_app
  end
  attr_accessor :failure, :response
  attr_reader :alerts, :probes, :creates, :joins, :screens
  def initialize
    @alerts, @probes, @creates, @joins, @screens, @response = [], [], [], [], [], []
  end
  def run_network_task(*)
    @in_task = true
    yield
  ensure
    @in_task = false
  end
  def server_table(name, uuid)
    raise 'Network read escaped managed task' unless @in_task
    @probes << [name, uuid]
    self
  end
  def select(where:, limit:)
    raise @failure if @failure
    raise 'Not a bounded, account-scoped probe' unless where == {'account' => 'alice'} && limit == 1
    @response
  end
  def alert(message); @alerts << message; end
  def game_definition(_id); GameRoomGames::Deathmatch.new; end
  def game_join_allowed?(table)
    game_definition('deathmatch').table_join_error(JSON.parse(table['game_options']), viewer: 'Alice', owner: 'Bob').nil?
  end
  def create_configured_table(_game, configuration); @creates << configuration; configuration; end
  def announce_joined_room(row); @joins << row; end
  def show_table_screen(row); @screens << row; end
  prepend GameRoomDeathmatch::TestMatchProgram
end
