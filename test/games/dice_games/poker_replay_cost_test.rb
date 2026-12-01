require_relative '../../support/dice_games'
require_relative '../../support/assertions'
require_relative '../../../lib/game_repository'

include DiceGamesSupport
include GameRoomTest::Assertions

class CountedDicePoker < GameRoomGames::DicePoker
  attr_accessor :applied
  private def apply_event(...)
    self.applied = applied.to_i + 1
    super
  end
end

game = CountedDicePoker.new
repo = GameRepository.new(nil, transport: Object.new)
session = dice_session(game, round_limit: 1).merge('__players' => %w[Alice Bob], 'table_id' => 81)
moves = [%w[Alice ante 1], %w[Alice roll 1,1,2,3,4], %w[Alice stand 1], %w[Bob roll 2,3,4,5,6]]
rows = moves.map.with_index(1) { |(actor, action, value), id| dice_event(id, actor, action, value).merge('__insertion_user' => actor) }
snapshot = ->(items, previous = nil) { GameRoomSnapshot::EventLog.from_owned(items, previous: previous) }
before = snapshot.call(rows.first(3))
full = snapshot.call(rows, before)
game.replay(session, before, repo)
game.applied = 0
replay = game.replay(session, full, repo)
assert_equal(1, game.applied, 'Appending one authenticated roll replayed earlier turns')
game.applied = 0
assert_equal(replay, game.replay(session, full, repo))
assert_equal(0, game.applied, 'Unchanged roll reapplied the whole deal')
assert_equal(GameRoomGames::DicePoker.new.replay(session, rows, repo), replay)
assert(full.last.equal?(replay.accepted_events.last), 'Accepted roll is not the original snapshot row')
assert(game.describe_event(full.last, repo, replay, 'Bob').one? { |s| s.include?('2, 3, 4, 5, 6') })
%w[Alice Observer].each do |viewer|
  assert_equal(['Bob rolls the dice.'], game.describe_event(full.last, repo, replay, viewer))
end
different = snapshot.call(rows.map { |r| r['id'] == 2 ? r.merge('value' => '6,6,6,6,6') : r })
changed = game.replay(session, different, repo)
assert_equal([6,6,6,6,6], changed.state[:hands]['Alice'], 'A changed earlier roll reused an old hand')
assert_equal([1,1,2,3,4], replay.state[:hands]['Alice'], 'Reading a newer log modified the old hand')
puts 'PASS Dice Poker single-row append, unchanged read, old-row correction and viewer-specific roll'
