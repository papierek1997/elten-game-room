require_relative '../../../games/go'
require_relative '../../../lib/game_repository'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

repo = GameRepository.new(nil, transport: Object.new)
session = {'__id'=>219, 'table_id'=>455, '__players'=>%w[Alice Bob], '__game_revision'=>1,
  'options'=>JSON.generate('size'=>'19','variant'=>'area','komi'=>'6.5')}
players = session.fetch('__players')
positions = (0...361).to_a.shuffle(random: Random.new(1407))
raw = positions.first(220).each_with_index.map do |point,i|
  actor = players[i % 2]
  {'id'=>i+1, 'actor'=>actor, '__insertion_user'=>actor, 'action'=>'place', 'value'=>point.to_s}
end
# Use the game's legal placements. If a candidate was refused, reuse that
# mover for the next vacant intersection so the late position stays genuine.
ref = GameRoomGames::Go.new
current = ref.replay(session, [], repo)
chosen = []
raw.each do |row|
  actor = current.current_player
  row = row.merge('actor'=>actor, '__insertion_user'=>actor)
  next unless ref.send(:apply_go_event,current.state,'place',row.fetch('value'),actor)
  current.current_player = current.state[:current_player]
  chosen << row
end
assert(chosen.size >= 200, 'Fixture did not reach a late 19x19 board')

game = GameRoomGames::Go.new
applied = []
game.define_singleton_method(:apply_go_event) do |state, action, value, actor|
  applied << [action,value]
  super(state,action,value,actor)
end
before = GameRoomSnapshot::Log.from_owned(chosen[0...-1])
all = GameRoomSnapshot::Log.from_owned(chosen, previous: before)
older = game.replay(session, before, repo)
board_at_prefix = older.state[:stones].dup
applied.clear
latest = game.replay(session.merge('__game_revision'=>2), all, repo)
assert_equal([['place', chosen.last.fetch('value')]], applied, 'Re-evaluated earlier moves on a native revision')
assert_equal(older.state[:stones], board_at_prefix)
assert_equal(chosen.size+1, latest.state[:seen].size, 'The positional superko history was lost')
assert_equal(ref.replay(session, chosen, repo), latest)

amended = chosen.dup
amended[0] = amended.first.merge('action'=>'pass','value'=>'')
updated = game.replay(session, GameRoomSnapshot::Log.from_owned(amended), repo)
assert_equal(ref.replay(session, amended, repo), updated)
assert(latest.state[:seen] != updated.state[:seen], 'A corrected earlier move was ignored')
puts 'PASS late Go append reduces once and preserves superko, corrected history and old board ownership'
