require_relative '../../support/settings_widget'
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

game = GameRoomGames::Deathmatch.new
key = GameRoomDeathmatch::TestMatch::KEY
profile = GameRoomDeathmatch::TestMatch::DEFAULT_PROFILE
configuration = {game_options: game.normalize_options({}), private_table: false, table_name: 'Custom name'}
program = AccessProgram.new
assert(!defined?(GameRoomDeveloper), 'Admission requires optional tools')
assert(EltenGameRoom.instance_method(:game_join_allowed?).owner == GameRoomDeathmatch::TestMatchProgram,
  'Shared list/widget/invitation entry is not protected')

AccessProgram.deathmatch_progression_app = nil
test_table = {'game' => 'deathmatch', 'game_options' => JSON.generate(configuration[:game_options].merge(key => profile))}
ordinary = test_table.merge('game_options' => JSON.generate(configuration[:game_options]))
[true, false].each do |dev|
  $developer_mode = dev
  assert(program.create_configured_table(game, configuration).nil? && program.creates.empty?, 'Ordinary package created a table without XP access')
  [ordinary, test_table].each do |table|
    assert(!program.game_join_allowed?(table), 'Ordinary package bypassed access by joining a test table')
    assert(program.show_table_screen(table).nil? && program.screens.empty?, 'Reopening membership bypassed access')
    assert(program.run_network_task { game.build_start_guard(program, user: 'alice').consume(JSON.parse(table['game_options'])) }.is_a?(String),
      'Starting a retained table bypassed access')
  end
end
AccessProgram.deathmatch_progression_app = '11111111-1111-1111-1111-111111111111'
[true, false].each do |dev|
  $developer_mode = dev
  assert(program.create_configured_table(game, configuration), 'Ordinary package with access cannot create')
  [ordinary, test_table].each do |table|
    assert(program.game_join_allowed?(table), 'Ordinary package with access cannot join')
    assert(program.show_table_screen(table), 'Ordinary package with access cannot reopen')
  end
end
program.failure = EltenLink::Error.new(code: 'apps.tables.stamp_required')
assert(!program.game_join_allowed?(test_table), 'Confirmed permission denial bypassed optional-tools gate')
assert(program.create_configured_table(game, configuration).nil?, 'Confirmed denial created a test table without tools')
program.failure = nil
puts 'PASS ordinary package: creation, joining, retained membership and start require XP access, independent of ELTEN developer flag'
begin
  GameRoomDeathmatch::TestMatch.creation_options({}, access: :denied)
  raise 'Direct creation bypassed the ordinary-edition gate'
rescue ArgumentError => error
  assert(error.message.include?('developer tools'), 'Direct creation raised the wrong error')
end
other = {'game' => 'uno', 'game_options' => '{}'}
before = program.probes.length
program.show_table_screen(other)
assert(program.screens.last == other && program.probes.length == before, 'Deathmatch gate checked another game')

# Loading the real optional entry is the only difference between editions.
require_relative '../../../developer/entry'
AccessProgram.deathmatch_progression_app = nil
before = program.probes.length
result = program.create_configured_table(game, configuration)
assert(result[:game_options][key] == profile && program.probes.length == before, 'Unconfigured edition was not test-only')
assert(!result[:private_table] && result[:table_name] == 'Custom name', 'Test mode changes privacy or name')
assert(!configuration[:game_options].key?(key), 'Creation mutated a preset')
test_table = {'game' => 'deathmatch', 'game_options' => JSON.generate(result[:game_options])}
ordinary = test_table.merge('game_options' => JSON.generate(configuration[:game_options]))
assert(program.game_join_allowed?(test_table), 'Tools edition cannot join test mode')
assert(!program.game_join_allowed?(ordinary), 'Unconfigured client joined ordinary table')
program.announce_joined_room(test_table)
assert(program.alerts.last.include?('no real XP'), 'Test join was not announced')

AccessProgram.deathmatch_progression_app = '11111111-1111-1111-1111-111111111111'
[true, false].each do |dev|
  $developer_mode = dev
  program.failure = nil
  normal = program.create_configured_table(game, result) # even a stored test preset must be reclassified
  assert(!normal[:game_options].key?(key), 'Available client inherited preset test mode or used dev flag')
  assert(program.game_join_allowed?(ordinary), 'Available client rejected because of dev flag')
  guard = game.build_start_guard(program, user: 'alice')
  assert(program.run_network_task { guard.consume(configuration[:game_options]) } == true, 'Available start rejected')
  program.failure = EltenLink::Error.new(code: 'apps.tables.stamp_required')
  denied = program.create_configured_table(game, configuration)
  assert(denied[:game_options][key] == profile, 'Confirmed denial did not select test mode')
  assert(!program.game_join_allowed?(ordinary), 'Denied client joined ordinary match')
  assert(program.run_network_task { guard.consume(configuration[:game_options]) }.is_a?(String), 'Start did not recheck lost access')
  assert(program.run_network_task { guard.consume(denied[:game_options]) } == true, 'Denied test host cannot start')
end

[EltenLink::Error.timeout, EltenLink::Error.new(code: 'rate_limits.exceeded'),
 EltenLink::Error.new(code: 'apps.tables.not_found')].each do |failure|
  program.failure = failure
  count = program.creates.length
  assert(program.create_configured_table(game, configuration).nil? && program.creates.length == count,
    'Transient error or missing server table silently created test mode')
  assert(!program.game_join_allowed?(ordinary), 'Failed access check admitted ordinary match')
  before = program.probes.length
  assert(program.game_join_allowed?(test_table) && before == program.probes.length, 'Test join unnecessarily depends on XP service')
end
program.failure = nil
assert(program.create_configured_table(game, configuration), 'Next explicit attempt did not recover')
program.failure = EltenLink::Error.new(code: 'apps.tables.forbidden', response: {'error' => {'status' => 403}})
assert(program.create_configured_table(game, configuration)[:game_options][key] == profile, 'Explicit table permission denial ignored')
program.failure = EltenAPI::Tasks::Cancelled.new
begin
  program.create_configured_table(game, configuration)
  raise 'Cancelled task was accepted'
rescue EltenAPI::Tasks::Cancelled
end
program.failure = nil
program.response = nil
assert(program.create_configured_table(game, configuration).nil?, 'Invalid response treated as denial')
program.failure = NoMethodError.new('broken application')
begin
  program.create_configured_table(game, configuration)
  raise 'Programming error swallowed'
rescue NoMethodError
end

changed = game.table_options_after_edit(result[:game_options], configuration[:game_options].merge('frag_limit' => 20))
assert(changed[key] == profile && game.new_game_options(changed)[key] == profile, 'Edit or rematch converted test mode')
assert(!game.table_options_after_edit(configuration[:game_options], result[:game_options]).key?(key), 'Edit converted ordinary mode')
bad = test_table.merge('game_options' => JSON.generate(key => {}))
assert(!program.game_join_allowed?(bad), 'Malformed test profile bypassed admission')
assert(program.creates.length > 0 && program.probes.all? { |name, uuid| name == 'deathmatch_xp' && uuid == AccessProgram.deathmatch_progression_app },
  'Checked general Power Games tables instead of Deathmatch XP')
puts 'PASS default test mode, actual access independent of dev flag, public/private, presets, shared admission, retry, start recheck and immutable rematch mode'
