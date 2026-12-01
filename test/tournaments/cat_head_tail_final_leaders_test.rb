require_relative '../support/cat_head_tail'
require_relative '../../lib/tournaments/game_result'
require_relative '../../lib/tournaments/standings'

players = %w[Alice Bob Carol]
game = GameRoomGames::CatHeadTail.new
type = GameRoomTournaments::GameResult
[[[3,3,1], %w[alice bob], [3,3,0]], [[3,3,3], [], [2,2,2]], [[3,4,1], ['bob'], [2,4,0]]].each do |rolls, winners, points|
  rows = []
  players.zip(rolls).each do |who, die|
    rows << cht_event(rows.size+1,who,'roll',die)
    rows << cht_event(rows.size+1,who,'bank') unless die == 1
  end
  replay,_,session = cht_replay(game,players,rows,score_limit:3)
  assert(replay.finished? && replay.accepted_events == rows,'Rejected ordinary action')
  input = {game:game,replay:replay,players:players.map { |p| {'account'=>p.downcase} },
    options:JSON.parse(session.fetch('options')),events:rows,event_count:rows.size}
  result = type.from_replay(**input,result_policy:type::CURRENT_RESULT_POLICY)
  assert(result['draw'] == winners.empty? && result['winners'] == winners, 'Wrong tie for first place')
  records = [result.slice('participants','winners','scores','score_order','places').merge('id'=>'played')]
  standings = GameRoomTournaments::Standings
  table = standings.calculate(units:players.map(&:downcase),results:records,points:standings::MATCH_POINTS)
  by_player = table.to_h { |entry| [entry['unit'],entry['points']] }
  assert(players.map { |p| by_player.fetch(p.downcase) } == points, 'Points awarded to the wrong finishers')
  assert(result['scores'] == game.participant_scores(replay).transform_keys(&:downcase), 'Small points changed')
  next unless winners.size == 2
  assert(game.result_text(replay) == 'The game ended in a draw between Alice, Bob.' &&
    replay.history.last.text == game.result_text(replay), 'Game and tournament disagree about who tied')
  old = type.from_replay(**input,result_policy:type::WINNING_UNITS_RESULT_POLICY)
  assert(old['draw'] && old['winners'].empty?, 'Previously bound receipts must stay verifiable')
end
puts 'PASS Cat, head, tail: tied leaders, full draw, single winner, standings and previously bound receipt'
