require_relative '../../support/bingo'
require_relative '../../support/shared_finish_feedback'
include BingoChecksSupport

game = GameRoomGames::Bingo.new
players = %w[Alice Carol Bob]
repo = BingoChecksSupport::Repository.new(players)
session = bingo_session(game, variant: '90', marking: 'automatic', ball_interval: 3)
events = [bingo_event(1, 'Alice', 'start', format('%032x',77), time:1003)]
remaining = (1..90).to_a
remaining.shuffle(random: Random.new(178)).first(85).each do |ball|
  offset = remaining.index(ball)
  remaining.delete_at(offset)
  events << bingo_event(events.size+1, 'Alice', 'draw', (offset+1).to_s, time:1000+3*(events.size+1))
end
before = game.replay(session, events[0...-1], repo)
final = game.replay(session, events, repo)
check(final.accepted_events == events, 'One or more draws were rejected')
check(final.state[:awards].map { |award| award[:players] } == [['Alice'], ['Alice'], %w[Carol Bob]],
  'Fixture must distinguish the first two awards from the winning full ticket')
SharedFinishFeedback.check(game, before, final, %w[Carol Bob])
puts 'PASS winning the first two awards is not winning the game; both full tickets get final feedback'
