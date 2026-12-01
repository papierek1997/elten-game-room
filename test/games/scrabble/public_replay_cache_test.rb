require_relative '../../support/new_games_fixture'
require_relative '../../support/sequence_random'
require_relative '../../../lib/game_repository'
require_relative '../../../games/scrabble'

players = %w[Alice Bob Carol Dorota]
fixture = JSON.parse(File.read(File.join(__dir__, '../../fixtures/scrabble-placement-history.json')))
repo = GameRepository.new(nil, transport: Object.new)
session = {'__id'=>811, 'table_id'=>119, '__players'=>players, '__insertion_user'=>players.first,
  '__game_revision'=>1, 'options'=>JSON.generate(fixture.fetch('options'))}
cold = GameRoomGames::Scrabble.new
random = GameRoomRandom::SequenceSource.new([fixture.fetch('seed').to_s(16).rjust(32,'0')].pack('H*').bytes.map { |b| b + 1 } * 100)
rows, ends = [], []
view = cold.replay(session, rows, repo)
fixture.fetch('moves').each_with_index do |move, number|
  context = GameRoomGames::ActionContext.new(now: 1_800_000_000 + number, random_source: random)
  status, plan = cold.action_for(move.fetch('selection'), view, move.fetch('actor'), context: context)
  raise "Illegal fixture move #{number}: #{status}" unless status == :ok
  plan.events.each do |cmd|
    rows << {'id'=>rows.size+1, 'actor'=>move['actor'], '__insertion_user'=>move['actor'], 'action'=>cmd.action, 'value'=>cmd.value}
  end
  view = cold.replay(session, rows, repo)
  ends << rows.size
end
raise 'Failed to play complete known match' unless view.finished? && view.state[:scores] == fixture['scores']

hot = GameRoomGames::Scrabble.new
hot.extend(Module.new do
  attr_accessor :applied
  private
  def apply_replay_event(*)
    @applied = @applied.to_i + 1
    super
  end
end)
seal = ->(raw, previous=nil) { GameRoomSnapshot::Log.from_owned(raw, previous:previous) }
# The last move spans multiple native records. Starting at each fragment,
# verify that the late append neither replays old moves nor applies half a move.
old_log = seal.call(rows.take(ends[-2]))
old_view = hot.replay(session, old_log, repo)
before = Marshal.dump(old_view)
((ends[-2]+1)..rows.size).each do |length|
  hot.applied = 0
  log = seal.call(rows.take(length), old_log)
  result = hot.replay(session.merge('__game_revision'=>length), log, repo)
  ready = length == rows.size
  raise 'Old moves reduced or fragment prematurely applied' unless hot.applied == (ready ? 1 : 0)
  raise 'An incomplete append changed the position' unless result == (ready ? view : old_view)
  raise 'An old replay was mutated' unless Marshal.dump(old_view) == before
  old_log = log
end
hot.applied = 0
raise 'Unchanged history re-applied moves' unless hot.replay(session, old_log, repo) == view && hot.applied.zero?
# Never trust a once-valid deal under a different actor/roster. A corrected
# old fragment invalidates the dependent moves despite unchanged row IDs.
bad = rows.map.with_index { |row, i| i == 1 ? row.merge('__insertion_user'=>'outsider') : row }
raise 'Altered early author trusted' unless hot.replay(session, seal.call(bad), repo) == cold.replay(session, bad, repo)
changed = session.merge('__players'=>players.rotate)
raise 'Old seats used for a changed roster' unless hot.replay(changed, old_log, repo) == cold.replay(changed, rows, repo)
raise 'Sealed public cache changed the private or historical API' if cold.instance_variable_defined?(:@payload_replay_cache)
puts 'PASS authenticated late Scrabble move, every final fragment, identical cached/cold scores and invalidated old authorities'
