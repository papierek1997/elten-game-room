require_relative '../../support/room_interface'
require_relative '../../support/native_room_harness'
require_relative '../../../lib/mania_pisania/client'

game = GameRoomGames::ManiaPisania.new
room = NativeRoomHarness.new(game: game, users: %w[Alice Bob], options: {
  'variant' => 'free', 'text' => 'apple_tree', 'input' => 'keyboard', 'minutes' => 0
})
room.start
room.core.stack_entry_bytes = 1536
ctx = GameRoomGames::ActionContext.new(session_id: room.session['__id'], table_owner: 'Alice',
  random_source: GameRoomRandom::SeededSource.new(7))
room.submit('Alice', {'action' => 'start'}, context: ctx)
program = EltenGameRoom.allocate
program.define_singleton_method(:read_json) { |_path, default:| default }
make_client = lambda do |name, boundary = 0|
  client = game.build_client(program, transport: room.transports.fetch(name))
  client.bind_screen(session_id: ctx.session_id, table_id: room.table['__id'], owner: 'Alice', viewer: name, members: -> { room.users })
  client.update_table_control(room.session.merge('__event_id_base' => boundary))
  client.before_wait(room.replay(name), name)
  client
end
clients = room.users.to_h { |name| [name, make_client.call(name)] }
begin
  alphabet = 'abcdefghijklmnoprstuvwxyz0123456789ąćęłóśźż'.chars
  rng = Random.new(142)
  drafts = {'Alice' => 'ż', 'Bob' => Array.new(1450) { alphabet.sample(random: rng) }.join}
  drafts.each { |name, draft| draft.each_char { |ch| clients.fetch(name).instance_variable_get(:@practice).input(ch) } }
  id = '1' * 32
  room.submit('Alice', {'action' => 'save_begin', 'save_id' => id}, context: ctx)
  expected = clients.to_h do |name, client|
    client.before_wait(room.replay(name), name)
    [name, client.instance_variable_get(:@practice).snapshot]
  end
  assert(expected.all? { |name, row| row['buffer'] == drafts[name] }, 'Did not generate genuine partially typed words')
  pieces = Hash.new(0)
  first = {}
  until game.save_ready?(room.replay('Alice'))
    room.users.each do |name|
      replay = room.replay(name)
      next if replay.state[:saving][:checkpoints].key?(name)
      c = clients.fetch(name)
      c.before_wait(replay, name)
      ctx.local_data = c.context_data
      first[name] ||= ctx.local_data
      selection = game.automatic_action(replay, name, context: ctx)
      assert(selection && pieces[name] < 128, 'Transfer stalled or was unbounded')
      assert(!game.automatic_action(replay, (room.users - [name]).first, context: ctx), 'Another seat could submit this buffer')
      if (part = selection['part'])
        assert(part['index'] == pieces[name], 'Duplicate or missing chunk')
        if part['index'] == part['total'] - 1
          corrupt = selection.merge('part' => part.merge('text' => part['text'] + '!'))
          assert(game.action_for(corrupt, replay, name, context: ctx).first == :invalid, 'Corrupt final fragment was accepted')
        end
      end
      room.submit(name, selection, context: ctx)
      pieces[name] += 1
      now = room.replay(name)
      assert(!game.automatic_action(now, name, context: ctx), 'Stale UI resubmitted an accepted fragment')
      if selection['part'] && pieces[name] < selection['part']['total']
        assert(!now.state[:saving][:checkpoints].key?(name) && !game.save_ready?(now), 'Partial progress looked complete')
      end
    end
  end
  saved = room.replay('Alice')
  assert(pieces['Bob'] > 1 && saved.state[:saving][:checkpoints] == expected, 'Truncated, crossed or changed a checkpoint')
  assert(room.users.flat_map { |n| room.view(n).instance_variable_get(:@push_attempts).map(&:last) }
    .select { |p| p['kind'] == 'game_action' }.all? { |p| JSON.generate(p).bytesize <= 1536 }, 'Oversized native write was attempted')
  boundary = saved.state[:saving][:event_id]
  room.submit('Alice', {'action' => 'save_resume', 'save_id' => id}, context: ctx)
  room.submit('Alice', {'action' => 'save_begin', 'save_id' => '2' * 32}, context: ctx)
  ctx.local_data = first['Bob']
  assert(!game.automatic_action(room.replay('Bob'), 'Bob', context: ctx), 'Previous save supplied a new confirmation')
  [true, false].each do |during|
    room.submit('Alice', {'action' => 'save_cancel', 'save_id' => '2' * 32}, context: ctx) unless during
    cold = make_client.call('Bob', boundary)
    practice = cold.instance_variable_get(:@practice)
    assert(practice.paused? == during && practice.display_buffer == drafts['Bob'],
      'Reopening during or after an unconfirmed second save lost the previous confirmed word')
    cold.close
  end
  room.assert_converged('Each player uploaded a different, whole checkpoint')
ensure
  clients.each_value(&:close)
end
puts 'PASS two interleaved typing saves at 1536 bytes, stale/repeated and incomplete parts, Unicode and cold recovery'
