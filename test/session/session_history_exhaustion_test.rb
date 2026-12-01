require_relative '../support/session_runner'
require_relative '../../games/domino'
require_relative '../../games/mexican_train'
require_relative '../../games/cat_head_tail'

[GameRoomGames::Domino, GameRoomGames::MexicanTrain, GameRoomGames::CatHeadTail].each do |cls|
  game = cls.new
  assert(game.session_history_capacity(game.default_options).nil?, 'Default games must keep the normal allocation')
  assert(game.session_history_capacity(game.normalize_options('score_limit' => 5000)) == 32_768,
    'An unusually long points game received the short-room history budget')
end

h = NativeRoomHarness.new(game: GameRoomGames::Domino.new, users: %w[Alice Bob])
h.start
runner = runner_for(h)
begin
  # Emulate the native last slot locally without filling a real room.
  h.core.stack_entries = h.core.entries.size
  view = h.view('Alice')
  initial = view.calls[:push]
  h.as('Alice') { 8.times { runner.step } }
  error = runner.take_error
  assert(error.is_a?(EltenAPI::LiveSessions::StackFull) && runner.take_error.nil?, 'Missing or repeated permanent history notice')
  assert(!runner.instance_variable_get(:@sync).recovery_pending?, 'Permanent capacity refusal started a reconnect')
  blocked = view.calls[:push]
  assert(blocked == initial + 1, 'Expected exactly one native admission attempt')
  h.as('Alice') { 15.times { runner.step } }
  assert(view.calls[:push] == blocked && !h.replay('Alice').finished?, 'Repeated writes or invented result while full')
  assert(runner.presentation_snapshot && !h.core.closed, 'Full rooms must still be readable and leaveable')
  # A genuinely increased native grant frees the same table. A normal room
  # change wakes the worker; no periodic service requests are needed.
  h.core.stack_entries += 128
  h.transports.fetch('Alice').update_room(h.table, {'name' => 'Room with space'}, actor: 'Alice')
  step(h, runner, 'Alice', count: 8)
  assert(h.replay('Alice').state[:phase] == :playing, 'Actual free space did not restore ordinary play')
ensure
  runner.close
end
puts 'PASS higher limits on large tile games, one precise refusal, retained presentation and recovery on real free space'
