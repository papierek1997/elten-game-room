require_relative '../../support/deathmatch_session'
$game_room_test_user = 'Alice'

h = DeathmatchSessionTest::Harness.new(bots: 6, options: {'frag_limit' => 0})
begin
  h.advance(40)
  h.room.write('Alice', [{'action' => 'dm_kill', 'value' => '1:2:0'}, {'action' => 'dm_kill', 'value' => '2:0:2'}])
  h.clients['Alice'].instance_variable_set(:@engine, nil)
  h.advance(3)
  h.enter('Newcomer')
  native = h.room.view('Alice')
  push = native.method(:stack_push)
  faults = []
  native.define_singleton_method(:stack_push) do |packet, **options|
    action = packet.dig('data', 'events')&.first&.[]('action')
    if %w[dm_join dm_score_reset].include?(action) && !faults.include?(action)
      faults << action
      self.fail_next_push = :after
    end
    push.call(packet, **options)
  end
  3.times { h.surfaces['Newcomer'].on_deathmatch_command.call('join') }
  h.advance(220)
  replay = h.room.replay('Alice')
  assert(faults.sort == %w[dm_join dm_score_reset].sort, 'Did not inject lost replies for both takeover and reset')
  assert(replay.players[2] == 'Newcomer' && replay.players.length == 8, 'Lowest bot seat was not chosen after lost replies')
  assert(replay.state.values_at(:scores, :deaths, :kill_sequence) == [[1, 0, 0, 0, 0, 0, 0, 0], [1, 0, 0, 0, 0, 0, 0, 0], 2], 'Uncertain reset lost another seat score or kill sequence')
  assert(replay.accepted_events.count { |event| event['action'] == 'dm_score_reset' } == 1, 'Lost reply or duplicate Join duplicated the reset')
  assert(h.room.replay('Newcomer').to_h == replay.to_h, 'Takeover clients disagree after uncertain writes')
  old = h.room.events('Alice')
  h.leave('Newcomer')
  h.enter('Newcomer')
  h.surfaces['Newcomer'].on_deathmatch_command.call('join')
  h.advance(180)
  assert(h.room.replay('Alice').players[2] == 'Newcomer', 'New occupant could not reclaim its replacement bot')
  assert(h.room.events('Alice').first(old.length) == old, 'Repeated reclaim changed old events')
  assert(h.room.events('Alice').count { |event| event['action'] == 'dm_score_reset' } == 2, 'Repeated reclaim did not reset the new occupancy exactly once')
ensure
  h.close
end
puts 'PASS active runner/EventChannel: deterministic bot choice, lost join/reset replies, duplicate Join, fresh repeated reclaim and exact two-client replay'

[:owner].each do |change|
  h = DeathmatchSessionTest::Harness.new(bots: 6, options: {'frag_limit' => 0})
  begin
    h.advance(40)
    h.enter('Newcomer')
    transport = h.room.transports['Alice']
    append = transport.method(:append_game_action)
    injected = false
    transport.define_singleton_method(:append_game_action) do |**options|
      if options[:events].any? { |event| event.action == 'dm_join' } && !injected
        injected = true
        native = h.room.view('Alice')
        native.transfer_ownership(native.participants.find { |person| person.user == 'Bob' })
      end
      append.call(**options)
    end
    h.surfaces['Newcomer'].on_deathmatch_command.call('join')
    rejected = false
    begin
      100.times do
        h.advance
        break if injected
      end
    rescue GameRoomNetworkErrors::GamePaused
      rejected = true
    end
    assert(injected, "#{change}: test did not race the control boundary")
    assert(rejected, 'Stale owner write was not rejected by native authority validation')
    replay = h.room.replay('Alice')
    assert(GameRoomParticipants.bot?(replay.players[2]), "#{change}: expired worker claimed a seat")
    assert(replay.accepted_events.none? { |event| event['action'] == 'dm_score_reset' }, "#{change}: rejected control caused a reset")
  ensure
    h.close
  end
end
puts 'PASS owner/epoch change at the normal action boundary leaves no seat takeover or reset'

h = DeathmatchSessionTest::Harness.new(bots: 6, options: {'frag_limit' => 0})
begin
  h.advance(40)
  h.enter('Newcomer')
  h.surfaces['Newcomer'].on_deathmatch_command.call('join')
  h.advance(20, execute: false)
  assert(h.clients['Alice'].context_data['deathmatch_join'] == 'Newcomer', 'Close fixture never queued a join')
  h.clients['Alice'].close
  h.advance(30)
  assert(h.room.events('Alice').empty? && h.clients['Alice'].context_data.empty?, 'Closed client still published a join')
ensure
  h.close
end
puts 'PASS client close cancels a queued join before publication without a detached replacement worker'
