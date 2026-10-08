require_relative '../../support/session_runner'
require_relative '../../../games/deathmatch'

[false, true].each do |invited|
  unspecified = GameRoomGames::Uno.new
  unspecified.define_singleton_method(:admission_counts_bots?) { |_options| nil }
  cases = [
    [GameRoomGames::Deathmatch.new, {'frag_limit' => 0}, true],
    [GameRoomGames::Deathmatch.new, {'frag_limit' => 10}, false],
    [GameRoomGames::Deathmatch.new, {'mode' => 'team', 'frag_limit' => 0}, false],
    [GameRoomGames::Deathmatch.new, {'mode' => 'lms', 'frag_limit' => 0}, false],
    [GameRoomGames::Uno.new, {}, false],
    [unspecified, {}, false],
    [nil, {'frag_limit' => 0}, false]
  ]
  cases.each do |game, options, admitted|
    room = NativeRoomHarness.new(game: game, users: %w[Alice Bob Carol Dave Eve Frank Grace], bots: 1, options: options)
    room.start
    room.add_client('Newcomer')
    transport = room.transports.fetch('Newcomer')
    discovered = transport.discover_rooms.find { |row| row['__id'] == room.table['__id'] }
    if invited
      room.transports.fetch('Alice').invite_user(table_id: room.table['__id'], user: 'Newcomer',
        metadata: {'invitation_id' => 123})
    end
    status = room.as('Newcomer') do
      arguments = {table_id: room.table['__id'], owner: 'Alice', capacity: 8, user: 'Newcomer', table: discovered}
      invited ? transport.establish_membership(**arguments, invitation_id: 123) : transport.establish_membership_status(**arguments)
    end
    label = "#{game&.id || 'unknown'} #{options.inspect} via #{invited ? 'invitation' : 'discovery'}"
    expected = invited ? admitted : (admitted ? :joined : :full)
    assert(status == expected, "#{label}: expected #{expected}, got #{status}")
    assert(room.core.participants.key?('newcomer') == admitted, "#{label}: wrong native membership after admission")
    assert(room.core.capacity == 8, "#{label}: native capacity changed")
    assert(room.repositories['Alice'].snapshot_for(room.session).session['__players'].length == 8, "#{label}: admission changed playing seats")
    if admitted
      room.add_client('Ninth')
      unless invited
        result = room.as('Ninth') do
          room.transports.fetch('Ninth').establish_membership_status(table_id: room.table['__id'], owner: 'Alice',
            capacity: 8, user: 'Ninth', table: room.table)
        end
        assert(result == :full, 'Eight humans did not report full to a ninth discovery membership')
      else
        room.transports.fetch('Alice').invite_user(table_id: room.table['__id'], user: 'Ninth', metadata: {'invitation_id' => 124})
        begin
          room.as('Ninth') do
            room.transports.fetch('Ninth').establish_membership(table_id: room.table['__id'], owner: 'Alice',
              capacity: 8, user: 'Ninth', invitation_id: 124, table: room.table)
          end
          raise 'Eight humans allowed a ninth invitation membership'
        rescue EltenLink::Error => error
          assert(error.code == 'full', 'Invitation failed for a reason other than native capacity')
        end
      end
      assert(!room.core.participants.key?('ninth') && room.core.participants.length == 8, 'Rejected ninth participant left membership behind')
    end
  end
end
puts 'PASS admission policy: discovery and invitations, unlimited opt-in, finite/team/LMS/UNO/unknown unchanged, eight humans reject a ninth'

room = NativeRoomHarness.new(game: GameRoomGames::Deathmatch.new,
  users: %w[Alice Bob Carol Dave Eve Frank Grace], bots: 1, options: {'frag_limit' => 0})
room.add_client('Newcomer')
store = room.transports['Newcomer'].instance_variable_get(:@live_store)
store.instance_variable_get(:@program).define_singleton_method(:game_definition) { |_id| raise ArgumentError, 'resolution failure' }
assert(!room.join('Newcomer') && !room.core.participants.key?('newcomer'), 'Resolution failure admitted a human plus eight occupied places')
puts 'PASS conservative admission fallback for unknown/erroring game resolution and nil opt-in'

room = NativeRoomHarness.new(game: GameRoomGames::Deathmatch.new,
  users: %w[Alice Bob Carol Dave Eve Frank Grace Heidi], options: {'frag_limit' => 0})
room.start
runner = runner_for(room)
begin
  step(room, runner, count: 2)
  room.as('Bob') { room.transports['Bob'].deactivate_table(table_id: room.table['__id']) }
  step(room, runner, count: 3)
  snapshot = room.transports['Alice'].room_snapshot(room.table)
  assert(snapshot[:members].length == 7 && snapshot[:bots].empty?, 'Deathmatch still created a native replacement bot')
  room.add_client('Newcomer')
  transport = room.transports['Newcomer']
  discovered = transport.discover_rooms.find { |row| row['__id'] == room.table['__id'] }
  status = room.as('Newcomer') do
    transport.establish_membership_status(table_id: room.table['__id'], owner: 'Alice', capacity: 8,
      user: 'Newcomer', table: discovered)
  end
  puts "Unlimited native admission after departure: humans=7 bots=0 native_capacity=#{room.core.capacity}, status=#{status}, remains_member=#{room.core.participants.key?('newcomer')}"
  assert(status == :joined, 'Newcomer cannot enter the room to use Join game and take over its bot seat')
ensure
  runner.close
end
