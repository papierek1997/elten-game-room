require_relative '../../support/session_runner'
require_relative '../../../games/mania_pisania'
require_relative '../../../lib/mania_pisania/survival_rankings'

game = GameRoomGames::ManiaPisania.new
room = NativeRoomHarness.new(game: game, users: %w[Alice Bob], options: game.normalize_options(
  'variant'=>'survival', 'word_language'=>'en', 'difficulty'=>'easy', 'rounds'=>0))
room.start
room.add_client('Carol')
assert(room.join('Carol'), 'Observer could not join')
room.as('Alice') { room.transports.fetch('Alice').set_observer(room.table, true, actor: 'Alice', subject: 'Carol') }
ctx = GameRoomGames::ActionContext.new(random_source: GameRoomRandom::SeededSource.new(81))
start = -> { room.submit('Alice', {'kind'=>'command', 'action'=>'start'}, context: ctx) }
result = ->(user, words) do
  room.submit(user, {'kind'=>'typing','action'=>'result','round'=>room.replay(user).state.fetch(:round),
    'result'=>{'words'=>words,'errors'=>0,'wpm'=>42.0,'elapsed_ms'=>12_000,'levels'=>0,'assisted'=>false}}, context: ctx)
end
repo = room.repositories.fetch('Alice')
start.call
result.call('Alice', 9)
result.call('Bob', 40)
boundary = repo.event_id(room.replay('Alice').accepted_events.last)
room.as('Alice') do
  session = repo.snapshot_for(room.session).session
  guard = repo.control_change_guard(table: room.table, game: game, session: session, player: 'Bob', replacement: 'Carol')
  room.transports.fetch('Alice').replace_game_player(room.table, session_id: session.fetch('__id'),
    player: 'Bob', replacement: 'Carol', control_guard: guard)
end
room.instance_variable_set(:@session, repo.snapshot_for(room.session).session)
start.call
result.call('Alice', 6)
result.call('Carol', 3)
room.submit('Alice', {'kind'=>'command', 'action'=>'end'}, context: ctx)
last = room.replay('Carol')
rankings = GameRoomTyping::SurvivalRankings
assert(last.finished? && last.state.fetch(:rounds).first.fetch(:results).fetch('Carol')['words'] == 40,
  'The replacement must continue with the same seat score')
assert(rankings.candidate(last, 'Carol') == ['easy', 300] && rankings.candidate(last, 'Alice') == ['easy', 900],
  'A new occupant inherited another human account record')
assert(rankings.candidate(last, 'Bob').nil?, 'A former occupant was treated as the current player')
snap = repo.snapshot_for(room.session)
restored = game.replay(snap.session.merge('__event_id_base'=>boundary), snap.events, repo)
assert(rankings.candidate(restored, 'Alice') == ['easy', 600], 'A historical result was counted as a new record after restore')
puts 'PASS Survival ownership: scores follow the seat; records follow the author, excluding restored rows'
