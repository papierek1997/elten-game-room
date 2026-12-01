require_relative '../support/session_runner'
require_relative '../../games/four_in_a_row'

def two_seats
  h = NativeRoomHarness.new(game: GameRoomGames::FourInARow.new, users: %w[Alice Bob])
  h.start
  h.write('Alice', [GameRoomGames::EventCommand.new(action: 'drop', value: '3')])
  runner = runner_for(h, 'Bob')
  step(h, runner, 'Bob', count: 2)
  yield h, runner, h.view('Bob'), h.transports.fetch('Bob')
ensure
  runner&.close
end

def attempt(h, runner, expected)
  begin
    submit(h, runner, 'Bob')
  rescue expected
    return
  end
  raise "Expected #{expected} for the last slot"
end

# Either the game or an independent chat consumed the sole free slot before
# the client recovered. Only a receipt with the original ID can settle it.
[:before, :after].each do |fault|
  two_seats do |h, runner, native, transport|
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    runner.instance_variable_get(:@sync).instance_variable_set(:@clock, -> { now })
    h.core.stack_entries = h.core.entries.size + 1
    h.broker.automatic_delivery = false
    native.fail_next_push = fault
    attempt(h, runner, EltenAPI::LiveSessions::TimeoutError)
    uuid = native.instance_variable_get(:@push_attempts).last.first
    if fault == :before
      h.as('Alice') { h.transports.fetch('Alice').append_activity(table: h.table, kind: 'chat', actor: 'Alice', message: 'last slot') }
    end
    h.broker.deliver
    now += 20
    originals = native.calls[:push]
    h.as('Bob') { runner.step }
    error = runner.take_error
    after_recovery = native.calls[:push]
    8.times { now += 1; h.as('Bob') { runner.step } }
    assert(native.calls[:push] == after_recovery && runner.take_error.nil?, 'Blind retry or repeated notice in full room')
    if fault == :before
      assert(after_recovery == originals + 1 && GameRoomNetworkErrors.history_full?(error), 'First definitive refusal was lost')
      assert(h.replay('Alice').accepted_events.size == 1 && transport.pending_move_error(h.table['__id']), 'Unsent action was lost or counted')
      h.core.stack_entries += 2
      now += 30
      step(h, runner, 'Bob', count: 3)
      h.broker.deliver
    else
      assert(after_recovery == originals && !error, 'Already committed UUID produced another push or refusal')
    end
    assert(!transport.pending_move_error(h.table['__id']), 'Acknowledged intent is still pending')
    assert(h.core.entries.count { |entry| entry['message_id'] == uuid } == 1, 'Same move must settle exactly once, with its original ID')
    assert(h.users.all? { |user| h.replay(user).accepted_events.size == 2 }, 'Seats disagree on the last move')
    repo = h.repositories.fetch('Bob')
    assert(repo.consume_recovered_events(h.session).size == 1 && repo.consume_recovered_events(h.session).empty?, 'Receipt is not one-shot')
  end
end

# The quota read itself can become unavailable if the old membership expires
# immediately after definitive refusal. A delayed close must not interfere
# with the new membership or permanently pin the old refusal.
two_seats do |h, runner, old, transport|
  h.core.stack_entries = h.core.entries.size
  closed = old.instance_variable_get(:@closed_callbacks).dup
  old.instance_variable_get(:@closed_callbacks).clear
  original = old.method(:stack_push)
  old.define_singleton_method(:stack_push) do |packet, message_id:|
    original.call(packet, message_id: message_id)
  rescue EltenAPI::LiveSessions::StackFull
    remote_leave
    close_local(:expired, confirmed: true)
    raise
  end
  attempt(h, runner, EltenAPI::LiveSessions::StackFull)
  assert(transport.game_history_space(h.table).nil?, 'Expired membership should not advertise capacity')
  h.core.stack_entries += 12
  assert(h.join('Bob'), 'Same account could not return to the same table')
  closed.each { |callback| callback.call(:expired) }
  h.broker.deliver
  step(h, runner, 'Bob')
  assert(!runner.closed? && transport.game_history_space(h.table)[:free].positive?, 'Late close superseded current membership')
  assert(submit(h, runner, 'Bob').first == :ok && h.replay('Alice').accepted_events.size == 2, 'Refusal survived confirmed available space on rejoin')
end
puts 'PASS last-slot receipts before and after commit, no retry while definitely full, actual membership return with available capacity'
