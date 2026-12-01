require_relative '../../support/new_games_fixture'
require_relative '../../../games/war'

players = %w[Alice Bob Carol]
game = GameRoomGames::War.new
repository = NewGames116Repository.new(players)
play = lambda do |seed, limit|
  session = {'options'=>JSON.generate(game.normalize_options('battle_limit'=>limit, 'deck'=>'short'))}
  rows = [{'id'=>1, 'actor'=>'Alice', 'action'=>'deal', 'value'=>format('%032x', seed)}]
  replay = game.replay(session, rows, repository)
  until replay.finished?
    actor = replay.current_player
    replay = append_action(game,session,repository,rows,replay,actor,game.legal_actions(replay,actor).fetch(0))
    assert(rows.size <= 400 && replay.accepted_events == rows, 'Rejected or unbounded ordinary battle')
  end
  replay
end
[[0,35,[12,0,12],'The game ended in a draw between Alice, Carol.'],
 [232,25,[8,8,8],'The game ended in a draw.']].each do |seed,limit,counts,expected|
  replay = play.call(seed,limit)
  assert(replay.draw && !replay.winner && replay.state[:piles].values.map(&:size) == counts, 'Wrong War ending')
  assert(game.result_text(replay) == "The battle limit was reached. #{expected}" &&
    replay.history.last.text == expected, 'History or final result fails to identify the actual tied participants')
  assert(game.shortcut_feature_data(:table_cards,replay,'Observer')[:message] == 'No cards are on the table.',
    'C still describes cards already taken')
  assert(!game.shortcut_feature_data(:round_summary,replay,'Observer')[:message].empty?, 'V lost the settled battle')
end
replay = play.call(394,20)
assert(replay.winner == 'Alice' && replay.state[:battle] == 9 && replay.state[:carried].size == 13,
  'Expected a war in which nobody can play another battle')
table = game.shortcut_feature_data(:table_cards,replay,'Observer')[:message]
assert(table == '13 cards left from the previous war.', "Last cards lost or counted twice: #{table}")
assert(game.shortcut_feature_data(:round_summary,replay,'Observer')[:message] == 'No one takes the cards.',
  'The terminal war promises a nonexistent next battle')
puts 'PASS settled War: partial and full draws, collected and unclaimed tables, last battle, ordinary elimination'
