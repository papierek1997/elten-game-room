require 'json'
def _(text); text; end
require_relative '../../../games/deathmatch'
require_relative '../../../lib/game_repository'
require_relative '../../support/deathmatch_rules'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

fixture = DeathmatchRulesTest
game = GameRoomGames::Deathmatch.new
repository = GameRepository.new(nil, transport: fixture::Transport.new)
initial = %w[Alice Bob Carol]
bot = 'bot:9:1'
events = [fixture.event('dm_kill', '1:1:0', id: 1), fixture.event('dm_kill', '2:0:1', id: 2),
  fixture.event('dm_kill', '3:1:0', id: 11)]
changes = [{'id' => 10, 'players' => ['Alice', bot, 'Carol']}]
session = fixture.session(players: changes.last['players'], options: {'frag_limit' => 0}).merge(
  '__initial_players' => initial, '__seat_changes' => changes)
before = Marshal.dump([session, events])
replay = game.replay(session, events, repository)
assert(game.join_choice(replay, 'bOb') == 1, 'Original seat did not take priority over a free seat')
assert(game.join_choice(replay, 'Newcomer') == :append, 'Fresh player did not take a free seat before a bot')
selection = {'kind' => 'command', 'action' => 'dm_join', 'player' => 'Bob'}
context = fixture.context(join: 'Bob')
status, plan = game.action_for(selection, replay, 'Alice', context: context)
assert(status == :ok && JSON.parse(plan.events.first.value) == [0, 1, 'Bob'], 'Join did not reclaim the legacy bot index')
assert(game.automatic_action(replay, 'Alice', context: context) == selection, 'Reclaim was not scheduled through the accepted game path')
assert(Marshal.dump([session, events]) == before, 'Seat projection mutated source history')

['Bob', 'Newcomer'].each do |person|
  roster = ['Alice', person, 'Carol']
  current = session.merge('__players' => roster, '__seat_changes' => changes + [{'id' => 20, 'players' => roster}])
  replay = game.replay(current, events, repository)
  if person == 'Bob'
    assert(replay.state[:scores] == [1, 2, 0] && replay.state[:deaths] == [2, 1, 0], 'Returning human lost bot progress')
    assert(game.pending_score_reset(replay.state).nil?, 'Reclaim requested a fresh score')
    next
  end
  assert(game.pending_score_reset(replay.state) == '20:1', 'Fresh takeover did not require its exact control boundary')
  reset = fixture.event('dm_score_reset', '20:1', id: 21)
  [fixture.event('dm_score_reset', '20:1', id: 19), fixture.event('dm_score_reset', '10:1', id: 21),
    fixture.event('dm_score_reset', '20:1', id: 21, author: 'Mallory'), fixture.event('dm_kill', '4:0:1', id: 21)].each do |invalid|
    assert(game.replay(current, events + [invalid], repository).state == replay.state, 'Early/forged/stale reset or unreset kill was accepted')
  end
  accepted = game.replay(current, events + [reset], repository)
  assert(accepted.state.values_at(:scores, :deaths, :kill_sequence) == [[1, 0, 0], [2, 0, 0], 3], 'Reset changed another seat or the kill sequence')
  assert(accepted.history.select { |entry| entry.kind == :move }.first.text.include?('Bob'), 'Reclaim rewrote the historical human author')
  assert(accepted.accepted_events.first(3) == events, 'Accepted source events changed')
  assert(game.replay(current, events + [reset, reset.merge('__id' => 22)], repository).state == accepted.state, 'Duplicate reset changed the state')
  later = fixture.event('dm_kill', '4:1:0', id: 23)
  again = game.replay(current, events + [reset, later, reset.merge('__id' => 24)], repository)
  assert(again.state.values_at(:scores, :deaths, :kill_sequence) == [[1, 1, 0], [3, 0, 0], 4], 'Late duplicate erased new score')
  context = fixture.context
  assert(game.action_for({'kind' => 'command', 'action' => 'dm_score_reset', 'reset' => '20:1'}, replay, 'Mallory', context: context) == [:invalid, nil], 'Non-owner can propose a reset')
end
puts 'PASS legacy native history: seat priority, current reclaim proposal, original bot progress, exact reset boundary/authority, duplicate reset and immutable history'

manual = fixture.session(players: %w[Alice Dave Carol], options: {'frag_limit' => 0}).merge(
  '__initial_players' => initial, '__seat_changes' => [{'id' => 10, 'players' => %w[Alice Dave Carol]}])
replay = game.replay(manual, events.first(2), repository)
assert(replay.state.values_at(:scores, :deaths) == [[1, 1, 0], [1, 1, 0]], 'Manual human replacement lost the existing seat score')
assert(game.pending_score_reset(replay.state).nil?, 'Automatic bot takeover policy changed a manual human replacement')
assert(replay.history.select { |entry| entry.kind == :move }.first.text.include?('Bob'), 'Manual replacement renamed the old author')
puts 'PASS manual human replacement retains existing score and historical authors'
