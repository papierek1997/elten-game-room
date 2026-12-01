require_relative '../support/krowa'
require_relative '../../lib/tournaments/game_result'
require_relative '../../lib/tournaments/standings'

players = %w[Alice Bob Carol Dave]
units = players.map(&:downcase)
type = GameRoomTournaments::GameResult
{
  # Three different numbers of attempts; Dave did not guess the word.
  'distinct'=>[[%w[Dave las], %w[Alice las], %w[Alice dom], %w[Alice kot], %w[Bob kot], %w[Carol dom], %w[Carol kot]],
    [%w[bob], %w[carol], %w[alice], %w[dave]], [2,6,4,0]],
  'second'=>[[%w[Dave las], %w[Alice dom], %w[Alice kot], %w[Bob kot], %w[Carol dom], %w[Carol kot]],
    [%w[bob], %w[alice carol], %w[dave]], [3,6,3,0]],
  # The first group keeps the actual winners' order; it is not alphabetical.
  'first'=>[[%w[Dave las], %w[Alice dom], %w[Carol kot], %w[Bob kot], %w[Alice kot]],
    [%w[carol bob], %w[alice], %w[dave]], [2,5,5,0]]
}.each do |label, (moves, places, points)|
  h = KrowaTestGame.new(variant:'race', players:players, scoring:'attempts')
  assert(h.automatic==:ok, 'Unable to start a normal race')
  moves.each_with_index do |(actor, word), i|
    h.context.now += 1
    break if h.replay.state[:phase]==:revealing
    assert(h.guess(actor, word)==:ok && h.automatic==:ok, "Rejected guess: #{label}/#{i}")
  end
  4.times { break unless h.automatic==:ok }
  replay = h.replay
  assert(replay.finished?, 'Unfinished race')
  args = {game:h.game,replay:replay,players:units.map { |p| {'account'=>p} },
    options:replay.state[:options],events:h.events,event_count:h.events.size}
  result = type.from_replay(**args, result_policy:type::CURRENT_RESULT_POLICY)
  assert(result['places']==places && result['winners']==places.first && result['scores'].nil?,
    "Wrong groups or small points for #{label}: #{result.inspect}")
  published = result.slice('participants','winners','scores','places','score_order').merge('id'=>label)
  table = GameRoomTournaments::Standings.calculate(units:units,results:[published],points:GameRoomTournaments::Standings::MATCH_POINTS)
  assert(table.to_h { |r| [r['unit'],r['points']] }==units.zip(points).to_h, "Wrong match points for #{label}")
  old = type.from_replay(**args, result_policy:type::WINNING_UNITS_RESULT_POLICY)
  assert(!old.key?('places'), 'Already issued v8 result changed')
end
puts 'PASS four-player Word Race: ordinary finishing order, shared second, nonalphabetical shared first and previously issued results'
