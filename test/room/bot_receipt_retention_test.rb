require_relative '../support/session_runner'

# The host can leave after a successful append but before the worker next
# observes the stack. Only an evicted, durably acknowledged visit can retire.
h = NativeRoomHarness.new(game: GameRoomGames::TicTacToe.new, users: ['Alice'], bots: 1,
  options: {'bot_delay'=>0})
h.start
repo = h.repositories.fetch('Alice')
transport = h.transports.fetch('Alice')
runner = runner_for(h)
step(h, runner)
submit(h, runner)
step(h, runner)
gate = runner.instance_variable_get(:@turn)
assert(gate.waiting_for_confirmation? && h.events('Alice').size == 2, 'Expected one stored bot move awaiting observation')
id = h.table.fetch('__id')
runner.close
h.as('Alice') do
  transport.deactivate_table(table_id: id)
  limit = GameRoomLiveSessionStore::Retention::INACTIVE_LIMIT
  limit.times do |index|
    room = transport.create_room(name: "Next #{index}", game: 'test', owner: 'Alice', game_options: '{}', capacity: 8)
    next_id = room.fetch('__id')
    repo.bot_turn_controller(next_id)
    assert(repo.bot_turn_controller(id).equal?(gate), 'A retained visit lost its gate')
    transport.deactivate_table(table_id: next_id)
  end
  assert(transport.with_retained_rooms { |rooms| !rooms.key?(id) }, 'Visit was not evicted')
  repo.bot_turn_controller(id + 99999)
  assert(!repo.instance_variable_get(:@bot_turn_controllers).key?(id), 'Evicted acknowledged room leaked its controller')
  assert(gate.acquire(session_id: 7, actor: 'Alice', revision: [0,0]).nil?, 'Retired gate issued a stale lease')
end
[[], [101], [101,101], [101, -1]].each do |ids|
  pending = GameRoomBots::TurnController.new
  lease = pending.acquire(session_id: 42, actor: 'Alice', revision: [1,100])
  pending.submitting(lease, events: [{'action'=>'one'},{'action'=>'two'}])
  pending.submitted(lease, event_ids: ids)
  assert(!pending.retire_if_idle(detached: true) && pending.waiting_for_confirmation?,
    'Incomplete receipt released an uncertain move')
end
# The server turns a single race command into several acknowledged rows.
# Leave before the next worker tick can confirm them by reading the log.
require_relative '../games/duck_racing/bots_helpers'
game = DuckBotFixture.game
options = game.default_options.merge('bot_delay'=>0, 'word_language'=>'en', 'question_language'=>'en')
h = NativeRoomHarness.new(game: game, users: ['Alice'], bots: 2, options: options)
transport = h.transports.fetch('Alice')
h.as('Alice') do
  transport.set_observer(h.table, true, actor: 'Alice')
  bots = transport.room_snapshot(h.table)[:bots]
  session = h.repositories.fetch('Alice').start_session(table: h.table, game: game.id, players: bots,
    options: JSON.generate(options), recipients: ['Alice'])
  h.instance_variable_set(:@session, session)
end
runner = runner_for(h)
runner.instance_variable_get(:@context_template).local_data = {'duck_host'=>true,
  'duck_stack_entry_bytes'=>transport.game_action_limits(h.table)['max_stack_entry_bytes']}
runner.publish_view(session: h.session, replay: h.replay('Alice'), busy: false,
  context: runner.instance_variable_get(:@context_template))
step(h, runner)
first_size = h.events('Alice').size
runner.publish_view(session: h.session, replay: h.replay('Alice'), busy: false,
  context: runner.instance_variable_get(:@context_template))
step(h, runner)
rows = h.events('Alice')
gate = runner.instance_variable_get(:@turn)
assert(rows.length > first_size + 1 && h.replay('Alice').state[:race], 'Expected a server-expanded race')
assert(gate.waiting_for_confirmation?, 'Expected a submitted command before its observation')
runner.close
assert(!gate.retire_if_idle, 'Released a gate before detachment')
assert(gate.retire_if_idle(detached: true), 'Complete server-expanded move retained a detached controller')
race = rows.drop(first_size)
request = race.first.fetch('__server_random')
assert_equal('payload_seed', request.dig('recipe', 'kind'))
command = GameRoomServerRandom::Command.new(action: game.id, value: '', random_request: request)
[race.take(1), race.take(race.size - 1), race.reverse,
  race.map { |row| row.merge('__server_random'=>request.merge('id'=>SecureRandom.uuid)) }].each do |incomplete|
  pending = GameRoomBots::TurnController.new
  lease = pending.acquire(session_id: h.session['__id'], actor: race.first['actor'], revision: [0,0])
  pending.submitting(lease, events: [command])
  pending.submitted(lease, event_ids: incomplete.map { |row| row['__id'] }, rows: incomplete)
  assert(!pending.retire_if_idle(detached: true), 'Invalid seed receipt released the controller')
end
puts 'PASS receipt held while visit is retained and released after eviction'
