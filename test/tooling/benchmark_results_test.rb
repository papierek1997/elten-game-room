require 'rbconfig'
require_relative '../support/assertions'
require_relative '../../tools/benchmark-poker'

include GameRoomTest::Assertions

# Check what the tools actually exercise; there is no machine-specific time threshold.
out, err, status = Open3.capture3(RbConfig.ruby, File.expand_path('../../tools/benchmark-runtime.rb', __dir__),
  '--iterations', '1', '--games', 'spades,uno,battleship,scrabble')
assert(status.success?, err)
rows = JSON.parse(out).fetch('results').group_by { |row| row.fetch('game') }
views = %w[spades uno battleship scrabble].map do |game|
  values = rows.fetch(game).to_h { |row| row.values_at('phase', 'result') }
  assert_equal(values.fetch('replay'), values.fetch('snapshot_copy'))
  values.fetch('view')
end
assert_equal(4, views.uniq.size, 'Different game views produced the same digest')

# Use the running version as its own opponent, not a local Git revision.
report = PokerBenchmark.run(GameRoomGames::Poker, seed: 20261118, boards: 8)
draw = report.fetch(:rows).select { |row| row.fetch(:variant) == 'draw' }
assert_equal([50, 50], draw.map { |row| row.fetch(:big_blind) })
assert(report.fetch(:draw_uses_blinds))
assert(report.fetch(:rows).all? { |row| row.fetch(:gain_bb).zero? })
puts 'PASS benchmark cases: replay copy, game views and paired hands including Draw'
