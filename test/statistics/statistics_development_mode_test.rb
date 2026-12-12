require_relative "../support/settings_widget"
require_relative "../support/host_source"
require_relative "../support/statistics_tables"
module Programs
  class ProgramError < StandardError; end
end
%w[eltenlink/client eltenlink/apps eapi/tasks eapi/scheduler eapi/extensions].each do |source|
  require File.join(EltenTestHost.root, "src", source)
end

original_name = Session.method(:name)
original_token = Session.method(:token)
login = 'initial'
Session.define_singleton_method(:token) { login }
original_client = EltenLink::Client.method(:new)
original_queue = GameRoomStatistics::Queue.method(:new)
original_storage = GameRoomAnalyticsStorage.method(:new)
original_warning = Log.method(:warning)
original_developer_mode = $developer_mode
original_clock_ready = GameRoomClock.method(:synchronized?)
calls, warnings = [], []
account = "Alice"
Session.define_singleton_method(:name) { account }
EltenLink::Client.define_singleton_method(:new) do |*args|
  calls << :client
  original_client.call(*args).tap do |client|
    client.define_singleton_method(:api_data) { |*_args, **_options| calls << :raw_sdk; raise "Unexpected telemetry SDK request" }
  end
end
GameRoomStatistics::Queue.define_singleton_method(:new) do |**options|
  calls << :queue
  original_queue.call(**options)
end
GameRoomAnalyticsStorage.define_singleton_method(:new) do |program|
  calls << :storage_adapter
  program # The factory's isolated read_json/update_json methods below.
end
Log.define_singleton_method(:warning) { |message| warnings << message }

begin
  # This case tests enabling/disabling already queued data, not cold clock
  # acquisition (covered separately by statistics_audit_regressions_test).
  GameRoomClock.define_singleton_method(:synchronized?) { true }
  %w[Alice papierek].each do |user|
    account = user
    data = {}
    factory = Class.new(EltenGameRoom)
    factory.define_singleton_method(:app_runtime) { :runtime }
    factory.define_singleton_method(:server_app_uuid) { "11111111-1111-4111-8111-111111111111" }
    factory.define_singleton_method(:analytics_storage) { factory }
    factory.define_singleton_method(:read_json) do |path, default:|
      calls << :read_storage
      JSON.parse(JSON.generate(data.fetch(path, default)))
    end
    factory.define_singleton_method(:update_json) do |path, default:, &operation|
      calls << :write_storage
      state = JSON.parse(JSON.generate(data.fetch(path, default)))
      operation.call(state)
      data[path] = state
    end
    app = factory.new
    app.define_singleton_method(:live_sessions) { calls << :endpoint; raise "Development telemetry opened gameplay endpoint" }
    app.define_singleton_method(:alert) { |_message| calls << :alert }
    $developer_mode = true
    calls.clear
    assert(factory.statistics_service.nil? && factory.room_presence_collector.nil? && factory.sports_rankings_service.nil?,
      "Development mode constructed telemetry services for #{user}")
    assert(app.send(:statistics_observer_for, GameRoomGames::AxelPong.new).nil?, 'Development mode built a sports observer')
    factory.sports_rankings_tick
    app.send(:record_statistics_visit)
    app.send(:register_room_presence)
    assert(calls.empty? && warnings.empty?, "Development mode touched telemetry storage, queue, client or error reporting")

    $developer_mode = false
    service = factory.statistics_service
    collector = factory.room_presence_collector
    sports = factory.sports_rankings_service
    assert(service && collector && sports && factory.analytics_enabled?, "Normal mode no longer initializes analytics")
    # A report already being paged uses the native UI token, not a job token.
    # Revocation must also stop that captured store before another request.
    api = StatisticsMemoryApi.new
    table = api.tables.fetch(GameRoomStatistics::Schema::EVENTS)
    service.store.instance_variable_set(:@api, api)
    table.server_select_limit = 1
    2.times do |i|
      table.insert("event_key" => (i + 1).to_s * 64, "kind" => "visit", "game" => "",
        "day_key" => 20260929, "mode" => "", "person" => i + 1)
    end
    all = GameRoomStatistics::Periods.options(today: Date.new(2026, 9, 29), years: []).last
    table.after_select = ->(query, _) { $developer_mode = true if StatisticsMemoryTable.history_page?(query) }
    begin
      service.store.report(all)
      raise "An in-flight report continued after disabling statistics"
    rescue GameRoomStatistics::Unavailable
      assert(table.queries.count { |q| StatisticsMemoryTable.history_page?(q) } == 1, "Wrong page at disable")
    ensure
      $developer_mode = false
      table.after_select = nil
    end
    assert(service.store.report(all).fetch("visitors") == 2, "Re-enabled report did not recover")
    game = GameRoomGames::TicTacToe.new
    session = {"__id" => 7, "__players" => [user, "Bob"], "__statistics" => {
      "id" => "22222222-2222-4222-8222-222222222222", "mode" => "humans", "started_at" => 1_790_294_400}}
    replay = GameRoomGames::Replay.new(players: session.fetch("__players"), current_player: user)
    observer = app.send(:statistics_observer_for, game, service: service)
    sports_observer = app.send(:statistics_observer_for, GameRoomGames::AxelPong.new, service: service)
    start = -> { app.send(:record_statistics_start, session, game, service: service) }
    app.send(:record_statistics_visit)
    service.__send__(:persist_staged)
    sports_row = GameRoomSportsRankings::Result.build(identity: "development-#{user}", game: 'axel_pong',
      finished_at: 1_790_294_400, sides: [{'players' => [user], 'goals' => 11}, {'players' => ['Bob'], 'goals' => 0}], winner: 0)
    sports.__send__(:record, sports_row)
    sports.__send__(:persist_staged)
    assert(!data.fetch(GameRoomSportsRankings::Service::PATH).fetch('accounts').fetch(user.downcase).fetch('pending').empty?,
      'Normal mode did not preserve a sports result for the disable test')
    assert(!data.fetch(GameRoomStatistics::Queue::PATH).fetch("accounts").fetch(user.downcase).fetch("pending").empty?,
      "Normal mode did not preserve a pending visit for the disable test")
    collector.register do |_token|
      calls << :source_snapshot
      [LobbyRepository::TableSnapshot.new(table: {"__statistics_room_id" => "33333333-3333-4333-8333-333333333333",
        "game" => game.id, "status" => "waiting", "private" => true}, members: [user, "Bob"], bots: [], observers: ["Bob"])]
    end
    collector.store.define_singleton_method(:publish) { |rooms, **_options| calls << :presence_publish; true }
    service.store.define_singleton_method(:write_batch) { |entries, **_options| calls << :statistics_publish; entries.length }
    sports.store.define_singleton_method(:write_batch) { |entries, **_options| calls << :sports_publish; entries.length }
    pending = JSON.generate(data)

    definitions = []
    extension = Object.new
    triggered = []
    extension.define_singleton_method(:trigger) { |key| calls << :trigger; triggered << key; true }
    factory.define_singleton_method(:extension) do |name, &registration|
      definition = Programs::Extensions::Definition.new(name)
      registration.call(definition)
      definitions << definition.finalize!
      extension
    end
    factory.activate
    schedules = definitions.first.schedules.select { |definition| %w[statistics_upload room_presence sports_rankings_upload].include?(definition.key) }
    assert(schedules.length == 3, "Telemetry lifecycle schedules are missing")
    context = Struct.new(:token).new(EltenAPI::Tasks::CancellationToken.new)
    presence_job = factory.instance_variable_get(:@presence_job)
    presence_job.instance_variable_set(:@clock, -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) + 2 })
    factory.analytics_tick
    factory.sports_rankings_tick
    assert(triggered.sort == schedules.map(&:key).sort, "Not all three tasks were queued before disable: #{triggered}")
    triggered.clear
    $developer_mode = true
    calls.clear
    warnings.clear
    assert(factory.statistics_service.nil? && factory.room_presence_collector.nil? && factory.sports_rankings_service.nil?,
      'Development mode returned cached telemetry')
    begin
      sports.store.report(game: 'axel_pong', mode: 'singles', to_day: 20260929)
      raise "A captured sports store read a report in development mode"
    rescue GameRoomSportsRankings::Unavailable
      assert(!calls.include?(:raw_sdk), "Disabled sports report reached the SDK")
    end
    observer.call(session, replay)
    sports_observer.call(session, replay)
    app.send(:record_tournament_ranking, {}, {}, {}, [], 0)
    assert(!sports.observe(game: Object.new, session: nil, replay: Object.new), 'Captured sports observer ignored disabled context')
    assert(!sports.observe_tournament(game: Object.new, candidate: {}, match: {}, receipt: {}, players: [], finished_at: 0),
      'Captured tournament observer ignored disabled context')
    sports.flush(context.token)
    assert(sports.last_error.nil?, 'Expected sports disable was reported as an error')
    start.call
    app.send(:record_statistics_visit)
    app.send(:register_room_presence)
    schedules.each { |definition| definition.callback.call(context) }
    collector.heartbeat(context.token)
    assert(app.send(:read_room_activity, context.token, -> { true }).nil?,
      "Explicit room activity read did not return unavailable in development mode")
    assert(calls.empty?, "Disabled telemetry touched captured callbacks, snapshots, storage or publications: #{calls.inspect}")
    assert(warnings.empty?, "Expected development disable emitted sending-error messages")
    assert(JSON.generate(data) == pending, "Disabling analytics deleted or modified normal-mode pending history")

    $developer_mode = false
    assert(factory.statistics_service.equal?(service) && factory.room_presence_collector.equal?(collector) && factory.sports_rankings_service.equal?(sports),
      "Returning to normal mode discarded the pending services")
    observer.call(session, replay)
    start.call
    assert(warnings.empty?, "Normal-mode observers failed: #{warnings.inspect}")
    assert(!calls.include?(:write_storage), "Captured observers wrote storage on the calling thread")
    factory.analytics_tick
    factory.sports_rankings_tick
    assert(triggered.sort == schedules.map(&:key).sort, "Disabled callbacks stranded pending jobs: #{triggered}")
    schedules.each { |definition| definition.callback.call(context) }
    assert(calls.include?(:write_storage), "The managed worker did not persist staged statistics")
    assert(calls.include?(:source_snapshot) && calls.include?(:presence_publish) && calls.include?(:statistics_publish) && calls.include?(:sports_publish),
      "Normal-mode scheduled telemetry no longer works")
    assert(data.fetch(GameRoomStatistics::Queue::PATH).fetch("accounts").fetch(user.downcase).fetch("pending").empty?,
      "Normal-mode upload did not acknowledge preserved history")
    assert(warnings.empty?, "Normal-mode recovery emitted telemetry failures: #{warnings.inspect}")
    assert(data.fetch(GameRoomSportsRankings::Service::PATH).fetch('accounts').fetch(user.downcase).fetch('pending').empty?,
      'Normal-mode upload did not acknowledge preserved sports results')
    login = login + '-next'
    assert(!service.visit && !sports.send(:active_store_user), 'A captured callback ran after a same-account login change')
    assert(!factory.statistics_service.equal?(service) && !factory.sports_rankings_service.equal?(sports) &&
      !factory.room_presence_collector.equal?(collector), 'A new login reused an earlier analytics context')
    factory.stop_sports_rankings
    factory.stop_analytics
  end
ensure
  GameRoomClock.define_singleton_method(:synchronized?, original_clock_ready)
  $developer_mode = original_developer_mode
  Session.define_singleton_method(:name, original_name)
  Session.define_singleton_method(:token, original_token)
  EltenLink::Client.define_singleton_method(:new, original_client)
  GameRoomStatistics::Queue.define_singleton_method(:new, original_queue)
  GameRoomAnalyticsStorage.define_singleton_method(:new, original_storage)
  Log.define_singleton_method(:warning, original_warning)
end
puts 'PASS shared development-mode suppression: general/presence/sports, cold factories, captured ordinary/tournament callbacks, workers, preserved queues and normal-mode recovery (member and author)'
