require_relative '../support/native_live_sessions'

# Use the actual leave/transfer, activity projection and native callback. A
# failed leave must not be heard, even when the ownership transfer succeeded.
%w[guest observer host].each do |role|
  broker = NativeLiveSessionsBroker.new
  server = ActivityTableDouble.new
  clients = %w[Alice Bob Carol].to_h do |name|
    program = ProgramDouble.new(broker.endpoint(name))
    tr = GameRoomTransport.new(program)
    activity = TableActivityRepository.new(server_tables: {'table_activity'=>server}, transport: tr)
    [name, [tr, activity, LobbyRepository.new(program, transport: tr, activity_repository: activity)]]
  end
  as = ->(name, &b) { Thread.current[:game_room_test_user] = name; b.call(*clients.fetch(name)) }
  table = as.call('Alice') { |_, _, lobby| lobby.create_table(name:'Leave boundary', game:'farkle', owner:'Alice').table }
  %w[Bob Carol].each { |name| as.call(name) { |_, _, lobby| raise unless lobby.join_table(table,name).entered? } }
  who, remaining = role == 'host' ? %w[Alice Bob] : %w[Bob Alice]
  as.call(who) { |_, _, l| l.set_observer(table,who,true) } if role == 'observer'
  as.call(who) do |tr, _, _|
    head = tr.change_table_voice(table, {'operation'=>'claim','previous'=>''}, actor:who)
    raise unless tr.change_table_voice(table, {'operation'=>'publish','previous'=>head[:voice]['head'],
      'channel_id'=>78,'name'=>'Test channel','password'=>''}, actor:who)[:accepted]
  end
  states = -> { as.call(remaining) do |tr, act, _|
    tr.maintain_pending_work
    [act.entries_for(table,viewer:remaining).select { |e| e.kind=='left' }.map(&:actor),
     act.global_entries.select { |e| e.kind=='left' }.map(&:actor), tr.table_voice(table)['status']]
  end }
  endpoint = broker.endpoint(who)
  leave = endpoint.method(:leave_session)
  endpoint.define_singleton_method(:leave_session) { |_| raise EltenAPI::LiveSessions::TimeoutError, 'lost before acceptance' }
  begin
    as.call(who) { |_, _, l| l.leave_table(table,who) }
    raise 'A timeout reported success'
  rescue EltenAPI::LiveSessions::TimeoutError
  end
  core = broker.cores.fetch(table['__live_session_id'])
  raise unless core.participants.key?(who.downcase) && core.owner == remaining
  raise "Premature or duplicate #{role} departure: #{states.call.inspect}" unless states.call == [[], [], 'ready']
  visit = core.participants.fetch(who.downcase)
  endpoint.define_singleton_method(:leave_session, leave)
  raise unless as.call(who) { |_, _, l| l.leave_table(table,who) } == :left
  raise if core.participants.key?(who.downcase)
  # Native delivery can be duplicated; only one member and activity are gone.
  broker.endpoint(remaining).sessions.first.participant_left(visit)
  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 3
  loop do
    result = states.call
    break if result == [[who], [who], 'none']
    raise "Missing or duplicate #{role} departure: #{result.inspect}" if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
    sleep 0.01
  end
  # A duplicate from the first visit may be delivered *after* the genuine
  # second departure, before the owner can publish it. Do not lose that visit.
  raise unless as.call(who) { |_, _, l| l.join_table(table,who).entered? }
  raise if core.participants.fetch(who.downcase).id == visit.id
  raise unless as.call(who) { |_, _, l| l.leave_table(table,who) } == :left
  broker.endpoint(remaining).sessions.first.participant_left(visit)
  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 3
  loop do
    result = states.call
    break if result == [[who,who], [who,who], 'none']
    raise "Rejoin lost a real #{role} departure: #{result.inspect}" if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
    sleep 0.01
  end
end
puts 'PASS guest, observer and former host: confirmed departure alone changes room/global history and creator invitation'
