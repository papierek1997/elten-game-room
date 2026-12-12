require_relative '../../support/darts_rankings'
require_relative '../../../lib/game_room_analytics_runtime'
require_relative '../../../lib/darts/rankings/runtime'
require 'tmpdir'

module EltenLink
  module Apps
    class << self
      attr_accessor :backend
      def schema(*args); backend.schema(*args); end
      def table(*args); backend.table(*args); end
    end
  end
end

module Session
  def self.name; 'Alice'; end
  def self.token; 'darts-ranking-fixture-token'; end
end

TableAccess = Struct.new(:state) do
  def available?; state == :available; end
end

class DartsRuntimeApp
  extend GameRoomAnalyticsRuntime
  extend GameRoomDartsRankings::Runtime
  class << self
    attr_accessor :root, :runtime
    def app_runtime; self.runtime ||= Object.new; end
    def server_app_uuid; 'darts-runtime-test'; end
    def data_path; root || raise('Unexpected data access'); end
  end
end

previous = $developer_mode
begin
  [false, true].each do |developer|
    $developer_mode = developer
    assert(DartsRuntimeApp.darts_rankings_service.nil?, 'Unknown access created a Darts ranking service')
    tables = TableAccess.new(:unchecked)
    DartsRuntimeApp.server_table_access = tables
    %i[unchecked stamp_required unavailable].each do |state|
      tables.state = state
      assert(DartsRuntimeApp.darts_rankings_service.nil?, "#{developer}/#{state}: denied access created a service")
      DartsRuntimeApp.darts_rankings_tick
      assert(DartsRuntimeApp.instance_variable_get(:@darts_rankings_context).nil?, 'Denied access retained a new context')
    end
    Dir.mktmpdir('darts-ranking-runtime-') do |root|
      api = EltenLink::Apps.backend = DartsRankingMemoryApi.new
      DartsRuntimeApp.root = root
      tables.state = :available
      requests = []
      extension = Object.new
      extension.define_singleton_method(:trigger) { |key| requests << key; true }
      DartsRuntimeApp.instance_variable_set(:@statistics_extension, extension)
      service = DartsRuntimeApp.darts_rankings_service
      assert(service && !service.last_error, "#{developer}: confirmed table access failed to create the service")
      assert(service.withdraw_public_records, 'Confirmed access did not stage an account operation')
      record = ranking_row("runtime-#{developer}", score:200, time:5000)
      assert(service.send(:enqueue, result_operation(record, publish:true)), 'The result was not staged')
      service.flush(nil, upload:false)
      assert(service.last_error.nil?, "Actual analytics storage refused the Darts queue: #{service.last_error.inspect}")
      path = File.join(root, GameRoomDartsRankings::Service::PATH)
      assert(File.file?(path), 'Darts did not use its durable application storage file')
      before = File.binread(path)
      $developer_mode = !developer
      assert(DartsRuntimeApp.darts_rankings_service.equal?(service), 'Changing developer mode disabled table-authorized Darts')
      tables.state = :stamp_required
      assert(requests == ['darts_rankings_upload'], 'Darts did not coalesce its pending callback')
      requests.clear
      DartsRuntimeApp.run_darts_rankings_job(nil)
      assert(DartsRuntimeApp.darts_rankings_service.nil?, 'Lost table access returned an enabled service')
      assert(!service.withdraw_public_records, 'A captured service staged a publication without table access')
      service.flush(nil, upload:false)
      assert(!service.flush, 'A captured worker uploaded after access was denied')
      DartsRuntimeApp.darts_rankings_tick
      assert(File.binread(path) == before, 'Lost access changed the persisted ranking queue')
      assert(api.table_object.rows.empty? && api.personal_tables.empty?, 'Denied access reached the tables')
      begin
        service.store.ranking(difficulty:'normal', category:'triple')
        raise 'A captured store read a ranking without table access'
      rescue GameRoomDartsRankings::Unavailable
      end
      begin
        service.store.highest_unlocked_difficulty
        raise 'A captured store read personal progress without table access'
      rescue GameRoomDartsRankings::Unavailable
      end
      tables.state = :available
      assert(DartsRuntimeApp.darts_rankings_service.equal?(service), 'Restoring access discarded the pending service')
      assert(File.binread(path) == before, 'Restoring access lost the durable queue')
      DartsRuntimeApp.darts_rankings_tick
      assert(requests == ['darts_rankings_upload'], 'An access change stranded the queued Darts job')
      DartsRuntimeApp.run_darts_rankings_job(nil)
      assert(!service.last_error, "Recovered Darts upload failed: #{service.last_error.inspect}")
      assert(api.table_object.rows.one? && api.personal_table.rows.one?, 'Recovery did not upload public and personal records')
      assert(service.store.ranking(difficulty:'normal', category:'triple').first['best_round_score'] == 200,
        'Table-authorized runtime could not read its uploaded record')
      assert(service.flush && api.table_object.rows.one?, 'An upload retry duplicated the public record')
      old_runtime = DartsRuntimeApp.runtime
      DartsRuntimeApp.runtime = Object.new
      assert(DartsRuntimeApp.darts_rankings_service.nil?, 'A new runtime inherited the old table-access decision')
      assert(!service.publish_saved_records, 'The old runtime staged a new operation')
      DartsRuntimeApp.runtime = old_runtime
      old_token = Session.method(:token)
      begin
        Session.define_singleton_method(:token) { 'other-darts-session' }
        DartsRuntimeApp.server_table_access = tables
        assert(!service.withdraw_public_records, 'Rechecking a new login enabled the earlier withdrawal callback')
        assert(!DartsRuntimeApp.darts_rankings_service.equal?(service), 'Darts kept the previous login context')
      ensure
        Session.define_singleton_method(:token, old_token)
      end
      DartsRuntimeApp.stop_darts_rankings
      DartsRuntimeApp.server_table_access = nil
    end
  end
ensure
  DartsRuntimeApp.stop_darts_rankings
  $developer_mode = previous
end
# The original publication decision belongs to that result, not a later
# refresh of the same finished game after changing the account setting.
[true, false].each do |original_setting|
  api, storage = DartsRankingMemoryApi.new, DartsRankingMemoryStorage.new
  build = -> { GameRoomDartsRankings::Service.new(program: Object.new, user:'Alice',
    storage:storage, store:store_for(api,'Alice'), current_user:-> { 'Alice' }) }
  svc = build.call
  record = ranking_row("setting-#{original_setting}",score:240,time:4000)
  first = result_operation(record,publish:original_setting)
  later = result_operation(record,publish:!original_setting)
  assert(svc.send(:enqueue,first), 'First Darts result was not staged')
  assert(!svc.send(:enqueue,later), 'Preference toggle replaced an already staged result')
  assert(svc.flush(nil,upload:false), 'Original result could not be persisted')
  svc.close; svc=build.call
  assert(svc.send(:enqueue,later) && svc.flush && !svc.last_error, 'Restarted worker rejected the original pending result')
  assert(api.personal_table.rows.one? && api.table_object.rows.size==(original_setting ? 1 : 0),
    'Refresh changed the visibility chosen for this result')
  svc.close; svc=build.call
  assert(svc.send(:enqueue,later) && svc.flush && !svc.last_error, 'Restarted worker rejected an already acknowledged result')
  begin
    svc.send(:enqueue,later.merge('total_score'=>239))
    raise 'A real change in score was accepted as a visibility toggle'
  rescue GameRoomStatistics::ConflictingPayload
  end
end
puts 'PASS Darts runtime: access gates, queue, opt-in at finish, restart and exact outcome comparison'
