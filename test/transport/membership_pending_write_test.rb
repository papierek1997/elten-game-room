require_relative '../support/session_runner'

# A deliberate exit cancels outstanding input. After an involuntary expiry,
# the same account reconnecting to the same game reconciles the original
# operation. Neither case may depend on when the old close callback runs.
%i[before after].product([true, false], %i[leave expired queue_overflow]).each do |lost_ack, late_close, departure|
  h = NativeRoomHarness.new(game: GameRoomGames::TicTacToe.new, users: %w[Alice Bob])
  h.start
  a = runner_for(h, 'Alice')
  b = runner_for(h, 'Bob')
  begin
    submit(h, a, 'Alice')
    assert_equal('Bob', h.replay('Bob').current_player)
    transport = h.transports.fetch('Bob')
    id = h.table.fetch('__id')
    old = h.view('Bob')
    h.broker.automatic_delivery = false
    old.fail_next_push = lost_ack
    begin
      submit(h, b, 'Bob')
      raise 'Expected a missing acknowledgement'
    rescue EltenAPI::LiveSessions::TimeoutError
    end
    assert(transport.pending_move_error(id))
    callbacks = old.instance_variable_get(:@closed_callbacks).dup
    old.instance_variable_set(:@closed_callbacks, []) if late_close
    if departure == :leave
      assert(transport.deactivate_table(table_id: id))
    else
      old.remote_leave
      old.close_local(departure, confirmed: departure == :expired)
    end
    assert(!transport.active_membership?(id))
    assert(h.join('Bob'))
    fresh = h.view('Bob')
    assert(!fresh.equal?(old))
    callbacks.each { |callback| callback.call(departure == :leave ? :left : departure) } if late_close
    pushes = fresh.calls[:push]
    h.as('Bob') { transport.reconcile(id) }
    h.broker.deliver
    expected_retry = lost_ack == :before && departure != :leave
    assert_equal(expected_retry ? 1 : 0, fresh.calls[:push] - pushes, "#{departure}/#{lost_ack}/late=#{late_close}: retries")
    assert_equal(expected_retry || lost_ack == :after ? 2 : 1, h.replay('Alice').accepted_events.count,
      'Unexpected number of placements after returning')
    if expected_retry
      assert_equal(old.instance_variable_get(:@push_attempts).last, fresh.instance_variable_get(:@push_attempts).last,
        'Recovery used a different identity or command')
    end
    assert_equal(nil, transport.pending_move_error(id))
  ensure
    a.close
    b.close
  end
end
puts 'PASS confirmed exit vs involuntary expiry: same-account reconciliation and exactly-once placement'
