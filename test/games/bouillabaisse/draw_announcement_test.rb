require_relative '../../support/dealt_card_games'
require_relative '../../support/final_event_transcript'
require_relative '../../../lib/game_sounds'

include GameRoomTest::Assertions
game = GameRoomGames::CATALOG.build('bouillabaisse')
players = %w[Alice Bob Carol Dave]
repo = GameRoomTest::DealtCardTable::Repository.new(players)
session = {'__id'=>412, '__players'=>players, 'game'=>game.id, 'options'=>JSON.generate(game.default_options)}
random = GameRoomRandom::SeededSource.new(49)
rows = []
replay = game.replay(session, rows, repo)
until replay.finished?
  raise 'Unbounded match' if rows.size >= 330
  actor = replay.current_player || players.first
  context = GameRoomGames::ActionContext.new(random_source:random)
  selection = game.automatic_action(replay,actor,context:context) || game.legal_actions(replay,actor).first
  status, plan = game.action_for(selection,replay,actor,context:context)
  assert_equal(:ok,status)
  fresh = plan.events.map { |c| {'id'=>rows.size+1, 'actor'=>actor, 'action'=>c.action, 'value'=>c.value} }
  rows.concat(fresh)
  game.incremental_replay(replay,session,fresh,repo)
end
before = game.replay(session,rows[0...-1],repo)
after = game.replay(session,rows,repo)
assert_equal({'Alice'=>-75,'Bob'=>500,'Carol'=>-75,'Dave'=>245},game.participant_scores(after))
sentence = 'The game ended in a draw between Alice, Carol.'
assert_equal(sentence,game.result_text(after))
assert_equal(sentence,after.history.last.text.lines.first.chomp)
[players[1], 'Observer'].each do |viewer|
  assert_equal(sentence,FinalEventTranscript.read(game,repo,session,before,after,viewer).last)
end
assert_equal(%w[Alice Carol],game.tournament_placement_result(after,options:game.default_options)[:winners])
puts 'PASS partial Bouillabaisse draw: scores, announcement, history, observer and official placements agree'
