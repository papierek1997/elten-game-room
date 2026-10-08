require_relative '../../support/deathmatch_lms'
$game_room_test_user = 'Alice'
h = DeathmatchLMSTest::Harness.new
begin
  faults = []
  native = h.room.view('Alice')
  push = native.method(:stack_push)
  native.define_singleton_method(:stack_push) do |packet, **options|
    action = packet.dig('data', 'events')&.first&.[]('action')
    if %w[dm_kill dm_round_end dm_round_start].include?(action) && !faults.include?(action)
      faults << action
      self.fail_next_push = :after
    end
    push.call(packet, **options)
  end
  h.hit(1, 0)
  h.respawn(0)
  h.end_round
  assert(h.replay.state[:round_scores] == [1, 0], 'Uncertain result awarded the round twice')
  h.enter('Carol')
  h.native_bus.sessions['Carol'].fail_next = true
  h.join_game('Carol')
  assert(h.replay.state[:round_phase] == :intermission && h.replay.state[:lives][2] == 0, 'Intermission entrant started early')
  host, guest = h.clients.values_at('Alice', 'Bob')
  deadline = host.instance_variable_get(:@round_restart_at)
  old_state = h.native_bus.sessions['Alice'].sent.reverse.find { |data, _| JSON.parse(data).dig('d', 'action') == 'snapshot' }.first
  old_input = h.native_bus.sessions['Bob'].sent.last.first
  old_command = h.native_bus.sessions['Bob'].instance_variable_get(:@reliable_sent).find { |data, _| JSON.parse(data).dig('d', 'command') == 'fire' }.first
  h.channels['Bob'].reconnect(reason: 'lms-test')
  h.advance(20)
  assert(host.instance_variable_get(:@round_restart_at) == deadline, 'Guest reconnect moved the authoritative deadline')
  h.now = deadline
  h.advance(5, seconds: 0)
  assert(faults.sort == %w[dm_kill dm_round_end dm_round_start].sort, 'Uncertain-write scenarios were not all exercised')
  assert(h.replay.state[:round] == 2 && h.replay.state[:lives] == [3, 3, 3], 'Lost start reply failed to reconcile')
  h.advance(10)
  before = Marshal.dump(host.engine.snapshot)
  generation = guest.instance_variable_get(:@generation)
  2.times do
    h.native_bus.sessions['Alice'].deliver('Bob', old_input)
    h.native_bus.sessions['Alice'].deliver_event('Bob', old_command)
    h.native_bus.sessions['Bob'].deliver('Alice', old_state)
  end
  h.advance(2, seconds: 0)
  assert(Marshal.dump(host.engine.snapshot) == before, 'Duplicate old-round input/command modified the fresh arena')
  assert(guest.instance_variable_get(:@generation) == generation && guest.snapshot['p'].all? { |row| row[3] == 100 }, 'Old snapshot rolled back the accepted new round')
  events = h.room.events('Alice')
  assert(events.count { |event| event['action'] == 'dm_kill' } == 4, 'Uncertain/retried engine kills duplicated')
  %w[dm_round_end dm_round_start].each do |action|
    assert(events.count { |event| event['action'] == action } == 1, "Uncertain #{action} duplicated")
  end
  h.assert_agreement
  puts 'PASS native reliable failure/retry, lost durable kill/end/start replies, intermission join, guest reconnect and duplicate delayed old-round state/input/fire'
ensure
  h.close
end

h = DeathmatchLMSTest::Harness.new
begin
  h.enter('Watcher')
  h.end_round
  old_deadline = h.clients['Alice'].instance_variable_get(:@round_restart_at)
  h.now = old_deadline - 0.5
  h.transfer_to('Watcher')
  host = h.clients['Watcher']
  assert(host.host? && host.instance_variable_get(:@side).nil?, 'Host handover did not create an observer authority')
  deadline = host.instance_variable_get(:@round_restart_at)
  assert(deadline > old_deadline && h.replay.state[:round] == 1, 'Handover shortened/skipped the conservative pause')
  assert(h.clients['Alice'].context_data.values.compact.empty?, 'Former host still publishes authoritative proposals')
  h.now = deadline - 0.01
  h.advance(2, seconds: 0)
  assert(h.replay.state[:round] == 1, 'New observer host restarted early')
  h.now = deadline
  h.advance(5, seconds: 0)
  assert(h.replay.state[:round] == 2, 'Observer authority could not commit the restart through SessionRunner')
  h.assert_agreement
  assert(h.room.events('Bob').last['__authority_user'] == 'Watcher', 'New round lacks accepted new-owner authority')
  puts 'PASS owner/epoch handover to observer: former authority inactive, full conservative ten-second pause and accepted restart on all clients'
ensure
  h.close
end
