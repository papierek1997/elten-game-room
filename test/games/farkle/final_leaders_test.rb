require_relative '../../support/farkle'
require_relative '../../support/shared_finish_feedback'

players = %w[Alice Bob Carol]
game = GameRoomGames::Farkle.new
repo = FarkleRepository.new(players)
options = game.new_game_options('score_limit'=>100,'entry_minimum'=>0,'turn_minimum'=>0)
session = {'options'=>JSON.generate(options)}
bank = ->(id, actor) { [farkle_event(id,actor,'roll','3,4,5,6,1,2'),
  farkle_event(id+1,actor,'keep','0,1,2,3,4,5'),farkle_event(id+2,actor,'bank')] }
first_two = bank.call(1,'Alice') + bank.call(4,'Bob')
[[[farkle_event(7,'Carol','roll','2,2,3,3,4,6')],%w[Alice Bob]], [bank.call(7,'Carol'),[]]].each do |last, leaders|
  rows = first_two + last
  before, final = [rows[0...-1], rows].map { |entries| game.replay(session,entries,repo) }
  assert(final.accepted_events == rows, 'Rejected action in Farkle fixture')
  SharedFinishFeedback.check(game,before,final,leaders)
  rewards = players.map { |actor| game.bot_reward(final,actor) }
  assert(rewards == (leaders.empty? ? [0,0,0] : [1,1,-1]), 'A nonwinner received a draw reward')
  label = game.surface_spec(final,'Observer').zones.first.empty_label
  assert(label == game.result_text(final),'The final game field disagrees with the history')
end
puts 'PASS Farkle: shared first and true draw have different speech, results and participant-only cues'
