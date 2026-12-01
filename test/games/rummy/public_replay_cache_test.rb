require_relative '../../support/new_games_fixture'
require_relative '../../support/snapshot_work'
require_relative '../../../lib/game_repository'
require_relative '../../../games/rummy'

players = %w[Alice Bob]
session = {'__id'=>811, '__players'=>players, '__insertion_user'=>'Alice', 'options'=>'{}'}
repo = GameRepository.new(nil, transport: Object.new)
game = GameRoomGames::Rummy.new
timeline = []
append = lambda do |actor, data|
  GameRoomActionPayload.commands(game.id, data.merge('time'=>1_800_000_000)).each do |c|
    timeline << {'id'=>timeline.size+1, 'actor'=>actor, '__insertion_user'=>actor, 'action'=>c.action, 'value'=>c.value}
  end
end
append.call('Alice', {'action'=>'deal', 'seed'=>'0'*32, 'round'=>0, 'turn'=>0})
12.times do
  view = game.replay(session, timeline, repo)
  actor = view.current_player
  args = {'round'=>view.state[:round], 'turn'=>view.state[:turn]}
  if view.state[:drawn]
    append.call(actor, args.merge('action'=>'discard', 'card'=>view.state[:hands][actor].last))
  else
    append.call(actor, args.merge('action'=>'draw', 'depth'=>0))
  end
end
before = game.replay(session, timeline, repo)
raise 'Invalid public Rummy fixture' unless !before.finished? && before.accepted_events == timeline && !before.state[:drawn]
seal = ->(rows, previous=nil) { GameRoomSnapshot::Log.from_owned(rows, previous:previous) }
hot = GameRoomGames::Rummy.new
hot.extend(Module.new do
  attr_accessor :applied
  private
  def apply_replay_event(*)
    @applied = @applied.to_i+1
    super
  end
end)
length = timeline.size
log = seal.call(timeline.take(length))
old_view = hot.replay(session, log, repo)
unchanged = Marshal.dump(old_view)
append.call(before.current_player, {'action'=>'draw', 'depth'=>0, 'turn'=>before.state[:turn], 'round'=>before.state[:round]})
raise 'Final draw should span multiple wire records' unless timeline.size >= length+2
(length+1).upto(timeline.size) do |count|
  hot.applied = 0
  log = seal.call(timeline.take(count), log)
  result = GameRoomTest::SnapshotWork.without_prefix_walk { hot.replay(session, log, repo) }
  raise 'Old or partial move applied' unless hot.applied == (count == timeline.size ? 1 : 0)
  raise 'Wrong public position' unless result == game.replay(session, timeline.take(count), repo)
end
raise 'Modified a previously returned view' unless unchanged == Marshal.dump(old_view)
hot.applied = 0
raise 'Unchanged history re-applied moves' unless hot.replay(session, log, repo) == game.replay(session, timeline, repo) && hot.applied.zero?
bad = timeline.map.with_index { |e, i| i == length ? e.merge('__insertion_user'=>'Other') : e }
raise 'Changed authenticated author trusted' unless hot.replay(session, seal.call(bad), repo) == before
raise 'Cache did not recover when the correct fragments returned' unless hot.replay(session, log, repo) == game.replay(session, timeline, repo)
puts 'PASS public Rummy replays only complete new actions, rejects mismatched authors and keeps old hands unchanged'
