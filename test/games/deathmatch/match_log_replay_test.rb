require 'tmpdir'
require_relative '../../support/native_live_sessions'
require_relative '../../support/deathmatch_client'
require_relative '../../support/deathmatch_match_log'

module MatchLogReplayTest
  FIXTURE = JSON.parse(File.binread(File.expand_path('../../fixtures/deathmatch/from_start_match_log.json', __dir__)))
  Ledger = Struct.new(:owner) do
    def owner_at(_sequence); owner; end
  end

  class Delivery
    attr_reader :events, :changed_fields

    def initialize
      @store = GameRoomLiveSessionStore.new(Object.new)
      @events, @changed_fields = [], []
      @start = GameRoomLiveSessionStore::Record.new(packet: {'data' => {'event_id_base' => 0}})
    end

    def receive(row, estimated: false)
      sequence = row.fetch('event_id') / 100
      record = @store.send(:ingest_record, 20, sequence: sequence, message_id: "fixture-#{sequence}",
        sender: 'Alice', created_at: row.fetch('created_at') - (estimated ? 1 : 0), estimated_time: estimated,
        packet: {'version' => 2, 'kind' => 'game_action', 'actor' => 'Alice',
          'data' => {'session_id' => 300, 'sequence' => sequence - 16, 'events' => [row.slice('action', 'value')]}})
      record ||= @store.instance_variable_get(:@rooms).fetch(20).message_records.fetch(['alice', "fixture-#{sequence}"])
      event = @store.send(:expand_game_action, record, game_record: @start, ledger: Ledger.new('Alice')).first
      index = @events.index { |before| before['id'] == event['id'] }
      if index
        @changed_fields = event.keys.select { |key| @events[index][key] != event[key] }
        @events[index] = event
      else
        @events << event
      end
    end

    def replay
      session = DeathmatchMatchLogTest.session(players: FIXTURE.fetch('players'))
      session['options'] = JSON.generate(FIXTURE.fetch('options'))
      DeathmatchMatchLogTest.replay(@events, session: session)
    end
  end

  def self.run(correct_time:)
    delivery = Delivery.new
    h = DeathmatchClientTest::Harness.new(players: FIXTURE.fetch('players'), viewers: ['Alice'],
      options: FIXTURE.fetch('options'), engine_factory: ->(**args) { GameRoomDeathmatch::Engine.new(**args) })
    client, program = h.clients.fetch('Alice'), h.programs.fetch('Alice')
    storage = DeathmatchMatchLogTest::Storage.new
    recorder = GameRoomDeathmatch::MatchLog.new(program: program, match_id: 'a' * 24, viewer: 'Alice',
      initial_players: FIXTURE.fetch('players'), clock: -> { h.now }, storage: storage,
      server_started_at: FIXTURE.fetch('started_at'))
    program.define_singleton_method(:deathmatch_preferences) { {'match_log' => true} }
    client.instance_variable_set(:@match_log, recorder)
    client.send(:refresh_match_log_setting)
    client.before_wait(delivery.replay, 'Alice')
    engine = client.engine
    live_rows = {}
    publish = lambda do |row, accept: true|
      h.now = row.fetch('created_at') - FIXTURE.fetch('started_at') - 0.5
      if row['action'] == 'dm_kill'
        seq, killer, victim = row.fetch('value').split(':').map(&:to_i)
        engine.players.each { |player| player.health, player.shield_left = 100, 0 }
        engine.send(:damage, killer, victim, 100)
        assert(engine.kill_sequence == seq, 'Fixture did not produce the expected real-engine kill')
      end
      delivery.receive(row, estimated: correct_time && row['value'] == '10:0:3')
      if accept
        client.before_wait(delivery.replay, 'Alice')
        live_rows[row['event_id']] = recorder.instance_variable_get(:@document)['events'].last
      end
    end
    FIXTURE.fetch('events').first(9).each { |row| publish.call(row) }
    before_dialog = storage.scheduled.last
    program.define_singleton_method(:show_deathmatch_settings) do |tick:, clock:|
      publish.call(FIXTURE.fetch('events')[9])
      publish.call(FIXTURE.fetch('events')[10], accept: false)
      tick.call
    end
    client.show_settings
    assert(client.engine.equal?(engine) && client.instance_variable_get(:@match_log).equal?(recorder),
      'Unchanged Ctrl+P replaced the engine or recorder')
    assert(!recorder.instance_variable_get(:@closed) && storage.documents.none? { |d| d.dig('header', 'flush_reason') == 'disabled' },
      'Unchanged Ctrl+P closed or disabled logging')
    assert(recorder.instance_variable_get(:@pending).key?(10), 'Settings save lost host evidence still awaiting acceptance')
    client.before_wait(delivery.replay, 'Alice')
    live_rows[FIXTURE.fetch('events')[10]['event_id']] = recorder.instance_variable_get(:@document)['events'].last
    assert(!storage.scheduled.last.dig('coverage', 'replay_changed'), 'Unchanged Ctrl+P changed the accepted prefix')
    assert(storage.scheduled.last['events'].select { |row| row['action'] == 'dm_kill' }.all? { |row| row['host'] },
      'Kills during unchanged settings lost host evidence')
    puts 'PASS unchanged Ctrl+P preserves engine, recorder, live prefix and host evidence during the modal'
    if correct_time
      delivery.receive(FIXTURE.fetch('events')[10])
      assert(delivery.changed_fields == ['created_at'], 'Delivery changed more than the server timestamp')
      puts "Delivery changed fields: #{delivery.changed_fields.inspect}"
      client.before_wait(delivery.replay, 'Alice')
    end
    publish.call(FIXTURE.fetch('events').last)
    client.close
    log = storage.last
    assert(log.fetch('final').slice(*FIXTURE.fetch('final').keys) == FIXTURE.fetch('final'), 'Fixture final counters differ')
    root = File.expand_path('../../../tmp', __dir__)
    FileUtils.mkdir_p(root)
    Dir.mktmpdir('match-log-replay-', root) do |directory|
      writer = GameRoomDeathmatch::MatchLogStorage.new(Struct.new(:data_path).new(directory))
      writer.send(:write, JSON.parse(JSON.generate(before_dialog)))
      writer.send(:write, JSON.parse(JSON.generate(log)))
      persisted = JSON.parse(File.binread(writer.path))
      missing = persisted.fetch('events').select { |row| row['action'] == 'dm_kill' && !row['host'] }.map { |row| row['seq'] }
      lost_times = persisted.fetch('events').count { |row| row['observed_seconds'].nil? }
      puts "replay_changed=#{persisted.dig('coverage', 'replay_changed').inspect}, missing_host=#{missing.inspect}, lost_live_times=#{lost_times}"
      assert(!persisted.dig('coverage', 'replay_changed') && missing.empty? && lost_times == 0,
        'Server timestamp correction rebuilt live history and lost host evidence')
    end
    assert(log['events'].all? { |row| row['observed_seconds'] == live_rows.fetch(row['event_id'])['observed_seconds'] },
      'Correction changed a live observation time')
    assert(log['events'][10]['created_at'] == FIXTURE.fetch('events')[10]['created_at'], 'Confirmed timestamp was not recorded')
  ensure
    h&.close
  end
end

MatchLogReplayTest.run(correct_time: false)
MatchLogReplayTest.run(correct_time: true)
puts 'PASS real-match sequence, unchanged settings, confirmed timestamps and retained live host evidence'
