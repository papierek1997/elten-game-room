require 'json'
def _(text); text; end
require_relative '../../../games/deathmatch'
require_relative '../../../lib/game_repository'
require_relative '../../support/deathmatch_rules'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
f = DeathmatchRulesTest
game = GameRoomGames::Deathmatch.new
repo = GameRepository.new(nil, transport: f::Transport.new)
%w[deathmatch team lms].each do |mode|
  session = f.session(players: %w[Alice Bob Carol Dave], options: {'mode' => mode})
  events = [f.event('dm_kill', '1:1:0', id: 1), f.event('dm_leave', '0:1:Bob', id: 2)]
  left = game.replay(session, events, repo)
  assert(left.accepted_events == events && !left.state[:active][1], "#{mode}: departure was not accepted")
  frozen = Marshal.dump([session, events, left])
  [f.event('dm_bot', '0:1:Bob', id: 2), f.event('dm_leave', '0:1:Bob', id: 3),
    f.event('dm_leave', '2:2:Carol', id: 3, author: 'Bob'), f.event('dm_kill', '2:1:0', id: 3),
    f.event('dm_kill', '2:0:1', id: 3), f.event('dm_join', '[0,1,"Bob"]', id: 3),
    f.event('dm_join', '[2,1.0,"Bob"]', id: 3), f.event('dm_join', '[2,9,"Bob"]', id: 3),
    f.event('dm_join', '[2,1]', id: 3), f.event('dm_join', '[bad', id: 3)].each do |invalid|
    assert(game.replay(session, events + [invalid], repo).to_h == left.to_h, "#{mode}: accepted stale/forged/invalid event #{invalid}")
  end
  join = f.event('dm_join', game.join_value(left, 'Bob'), id: 3)
  pending = game.replay(session, events + [join], repo)
  assert(game.pending_score_reset(pending.state) == '3:1', 'Reuse has no exact pending reset boundary')
  assert(pending.state[:scores][1] == 0 && pending.state[:deaths][1] == 0, 'Pending reset exposes the prior occupant score under a new name')
  reset = f.event('dm_score_reset', '3:1', id: 4)
  returned = game.replay(session, events + [join, reset], repo)
  assert(returned.state[:scores][1] == 0 && returned.state[:deaths][1] == 0, 'New occupancy did not reset')
  assert(returned.history.first(3) == left.history, 'Reset changed historical names or messages')
  assert(game.replay(session, events + [join, reset, join, reset], repo).to_h == returned.to_h, 'Duplicate reuse/reset changed the replay')
  assert(Marshal.dump([session, events, left]) == frozen, 'Replay mutated its input or earlier snapshots')
  context = f.context
  context.local_data['deathmatch_members'] = %w[Alice Carol Dave]
  before = game.replay(session, events.first(1), repo)
  selection = game.departure_action(before, context.local_data['deathmatch_members'])
  assert(game.action_for(selection, before, 'Bob', context: context) == [:invalid, nil], 'Guest can author departure')
  queued = f.context(join: 'Eve', kill: '2:1:0')
  queued.local_data['deathmatch_members'] = %w[Alice Carol Dave Eve]
  assert(game.automatic_action(before, 'Alice', context: queued)&.[]('action') == 'dm_kill', 'Departure/join overtook an already resolved kill')
  settled = game.replay(session, events.first(1) + [f.event('dm_kill', '2:1:0', id: 2)], repo)
  assert(game.automatic_action(settled, 'Alice', context: queued) == selection, 'Join overtook the pending departure after settling the kill')
  context.local_data['deathmatch_members'] << 'Bob'
  assert(game.action_for(selection, before, 'Alice', context: context) == [:invalid, nil], 'Returned membership did not invalidate a departure proposal')
  context.local_data['deathmatch_members'] = nil
  assert(game.departure_action(before, nil).nil?, 'Unknown membership was interpreted as everyone leaving')
end

session = f.session(options: {'frag_limit' => 10})
events = (1..10).map { |i| f.event('dm_kill', "#{i}:0:1", id: i) }
won = game.replay(session, events, repo)
assert(won.winner == 'Alice', 'Winner fixture did not finish')
assert(game.replay(session, events + [f.event('dm_bot', '0:0:Alice', id: 11)], repo).to_h == won.to_h, 'Departure changed an already final winner/scoreboard')
puts 'PASS all-mode pure replay: authentication, stale revisions, invalid seats, inactive kills, exact reset, duplicates, immutable history, membership revalidation and final winner retention'
