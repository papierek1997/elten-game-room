require_relative '../support/native_room_harness'

faults = []
%i[limit observer before_checkpoint].each do |edge|
  h = NativeRoomHarness.new(users: %w[Alice Bob])
  h.broker.automatic_delivery = false
  host = h.view('Alice')
  original = host.method(:stack_push)
  calls = nil
  limited = EltenAPI::LiveSessions::Error.new('rate limit')
  limited.define_singleton_method(:retry_after) { 95 }
  host.define_singleton_method(:stack_push) do |packet, **args|
    if edge == :limit && packet['kind'] == 'game_started'
      calls = self.calls[:read]
      raise limited
    end
    if edge == :before_checkpoint && packet['kind'] == 'room_state'
      h.as('Bob') { h.transports.fetch('Bob').set_observer(h.table, true, actor: 'Bob') }
    end
    original.call(packet, **args).tap do
      if edge == :observer && packet['kind'] == 'room_state'
        h.as('Bob') { h.transports.fetch('Bob').set_observer(h.table, true, actor: 'Bob') }
      end
    end
  end
  begin
    h.start
    faults << :published_with_observer
  rescue GameRoomLiveSessionStore::StartRosterChanged => error
    assert(edge != :limit && error.missing == ['Bob'])
  rescue EltenAPI::LiveSessions::Error => error
    raise unless error.equal?(limited)
    faults << :read_during_backoff unless calls && calls == host.calls[:read]
  end
  faults << :stored_start if h.broker.cores.values.first.entries.any? { |e| e.dig('packet','kind') == 'game_started' }
  if edge != :limit
    faults << :lost_observer if h.transports.values.any? { |tr| tr.room_snapshot(h.table, force: true)[:observers] != ['Bob'] }
  end
end
assert(faults.empty?, "Incorrect preflight or readback: #{faults.inspect}")
puts 'PASS ordinary start sees delayed role changes; explicit throttle does not cause a read'
