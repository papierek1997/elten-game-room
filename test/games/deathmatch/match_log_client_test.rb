require 'tmpdir'
require_relative '../../support/deathmatch_lms'
require_relative '../../support/deathmatch_match_log'
FileUtils.mkdir_p(File.expand_path('../../../tmp', __dir__))

Dir.mktmpdir('match-log-client-', File.expand_path('../../../tmp', __dir__)) do |root|
  h = DeathmatchLMSTest::Harness.new
  recorders = {}
  data_calls = []
  begin
    h.programs.each do |name, program|
      program.define_singleton_method(:data_path) { data_calls << name; File.join(root, name) }
      program.define_singleton_method(:deathmatch_preferences) { {'match_log' => false} }
      h.clients[name].send(:refresh_match_log_setting)
    end
    h.hit(0, 1)
    h.clients.each_value do |client|
      assert(client.instance_variable_get(:@match_log).nil?, 'OFF created a recorder')
    end
    assert(Dir.glob(File.join(root, '**', '*')).empty?, 'OFF created files or directories')
    assert(data_calls.empty?, 'OFF resolved the data directory')
    traffic = -> { h.native_bus.sessions.transform_values { |session| [session.sent.dup, session.reliable_sent&.dup] } }
    before_traffic = traffic.call
    h.programs.each do |name, program|
      program.define_singleton_method(:deathmatch_preferences) { {'match_log' => true} }
      h.clients[name].send(:refresh_match_log_setting)
      recorders[name] = h.clients[name].instance_variable_get(:@match_log)
    end
    assert(traffic.call == before_traffic, 'Enabling local logging sent a network packet')
    h.respawn(1)
    h.hit(0, 1)
    h.respawn(1)
    h.hit(0, 1)
    h.until_state('Round never ended') { h.replay.state[:round_phase] == :intermission }
    recorders.each_value { |recorder| recorder.storage.wait }
    host = JSON.parse(File.binread(recorders.fetch('Alice').storage.path))
    guest = JSON.parse(File.binread(recorders.fetch('Bob').storage.path))
    assert(host['header']['local_role'] == 'host' && guest['header']['local_role'] == 'guest', 'Role metadata differs')
    assert(host['events'].map { |row| row.values_at('action', 'value') } == guest['events'].map { |row| row.values_at('action', 'value') }, 'Clients logged different accepted histories')
    kills = host['events'].select { |row| row['action'] == 'dm_kill' }
    assert(kills.length == 3 && !kills.first['host'] && kills.drop(1).all? { |row| row['host'] }, 'Host evidence was not matched to committed real-engine kills')
    assert(guest['events'].none? { |row| row['host'] } && guest['host_observations'].empty?, 'Guest manufactured engine evidence')
    assert(host['events'].all? { |row| row.key?('match_seconds') }, 'Native server time was not projected into the log')
    assert(GameRoomDeathmatch::MatchLogAudit.new(host).findings.empty?, 'Real native runner history failed audit')
    h.transfer_to('Bob')
    h.clients.each do |name, client|
      assert(client.instance_variable_get(:@match_log).equal?(recorders[name]), 'Host handover started a second match log')
    end
    h.programs['Bob'].define_singleton_method(:deathmatch_preferences) { {'match_log' => false} }
    h.clients['Bob'].send(:refresh_match_log_setting)
    recorders['Bob'].storage.wait
    disabled_bytes = File.binread(recorders['Bob'].storage.path)
    assert(h.clients['Bob'].engine.match_log.nil?, 'Turning OFF retained the engine observer')
    h.advance(20)
    h.close
    recorders.each_value { |recorder| recorder.storage.wait }
    recorders.each_value do |recorder|
      assert(recorder.storage.error.nil?, "Flush error: #{recorder.storage.error}")
      assert(%w[closed disabled].include?(JSON.parse(File.binread(recorder.storage.path))['header']['flush_reason']), 'Client close did not persist final local state')
    end
    assert(File.binread(recorders['Bob'].storage.path) == disabled_bytes, 'OFF wrote a later frame/close into the disabled log')
    assert(JSON.parse(File.binread(recorders['Bob'].storage.path))['header']['local_role'] == 'host', 'Host handover was not reflected in metadata')
  ensure
    h.close
    recorders.each_value { |recorder| recorder.storage.wait }
  end
end

snapshots = [false, true].map do |enabled|
  storage = DeathmatchMatchLogTest::Storage.new
  recorder = DeathmatchMatchLogTest.recorder(storage)
  recorder.observe(DeathmatchMatchLogTest.replay, owner: 'Alice', host: true)
  engine = GameRoomDeathmatch::Engine.new(player_count: 2, seed: 42)
  recorder.attach_engine(engine) if enabled
  engine.players.each { |player| player.shield_left = 0 }
  engine.send(:damage, 0, 1, 100)
  kills = engine.drain_kills
  20.times { engine.step(0.1, inputs: {}) }
  [engine.snapshot, kills, engine.damage_sources(1)]
end
assert(snapshots[0] == snapshots[1], 'Passive observer changed engine snapshot, effects, RNG or accepted kill payload')
broken = DeathmatchMatchLogTest.recorder(DeathmatchMatchLogTest::Storage.new)
engine = GameRoomDeathmatch::Engine.new(player_count: 2)
broken.attach_engine(engine)
broken.instance_variable_set(:@clock, -> { raise IOError, 'logging clock failed' })
engine.players[1].shield_left = 0
engine.send(:damage, 0, 1, 100)
assert(engine.kill_sequence == 1 && engine.match_log.nil?, 'Observer failure interrupted combat or kept retrying')
puts 'PASS OFF=no recorder/files, live toggle, native host/guest runner history, late logging, round flush, close flush and deterministic OFF/ON engine equality'
