require 'json'
def _(text); text; end
require_relative '../../../games/deathmatch'
require_relative '../../../lib/game_repository'
require_relative '../../support/deathmatch_rules'

def assert(value, message); raise message unless value; end
fixture = DeathmatchRulesTest
game = GameRoomGames::Deathmatch.new
repository = GameRepository.new(nil, transport: fixture::Transport.new)
expected = {'deathmatch' => ['frag_limit', [10, 20, 50, 100, 0]], 'team' => ['team_frag_limit', [5, 10, 20]],
  'lms' => ['round_limit', [5, 10, 20]]}
expected.each do |mode, (key, choices)|
  options = game.normalize_options('mode' => mode)
  assert(options['mode'] == mode, "Missing mode #{mode}")
  visible = game.effective_option_definitions.select { |d| game.option_visible?(d, options) }
  assert(visible.map(&:key) == ['mode', 'map', key], "Wrong visible limits for #{mode}")
  assert(visible.last.choices.map(&:value) == choices && options[key] == 10, "Wrong choices/default for #{mode}")
end
assert(game.normalize_options('frag_limit' => 5)['frag_limit'] == 10, 'Old Deathmatch limit 5 did not normalize')
[5, 10, 20].each do |limit|
  assert(game.normalize_options('mode' => 'team', 'frag_limit' => limit)['team_frag_limit'] == limit, 'Old team limit was lost')
  assert(game.normalize_options(mode: 'team', frag_limit: limit.to_s)['team_frag_limit'] == limit, 'Old symbol/string team limit was lost')
end
assert(game.normalize_options('mode' => 'team', 'team_frag_limit' => 0)['team_frag_limit'] == 10, 'Team gained unlimited')
assert(game.normalize_options('mode' => 'lms', 'round_limit' => '5')['round_limit'] == 5, 'Round limit normalization failed')
[nil, 'invalid', -1, 99, false, [], {}].each do |value|
  assert(game.normalize_options('mode' => value)['mode'] == 'deathmatch', 'Invalid mode did not use the default')
  %w[frag_limit team_frag_limit round_limit].each do |key|
    assert(game.normalize_options(key => value)[key] == 10, "Invalid #{key} did not use the default")
  end
end
[5, 10, 20].each do |limit|
  session = fixture.session(options: {'mode' => 'team', 'team_frag_limit' => limit, 'frag_limit' => 0})
  events = limit.times.map { |i| fixture.event('dm_kill', "#{i + 1}:0:1", id: i + 1) }
  assert(!game.replay(session, events[0...-1], repository).finished?, 'Team ended below its limit')
  assert(game.replay(session, events, repository).winner == 'team:0', 'Team ignored its own limit in favor of inactive unlimited')
end
session = fixture.session(options: {'frag_limit' => 0})
events = 120.times.map { |i| fixture.event('dm_kill', "#{i + 1}:0:1", id: i + 1) }
unlimited = game.replay(session, events, repository)
assert(!unlimited.finished? && unlimited.state[:scores] == [120, 0], 'Unlimited ended or discarded frags')
events << fixture.event('dm_join', 'Carol', id: 121)
assert(game.replay(session, events, repository).players == %w[Alice Bob Carol], 'Unlimited refused a late entrant')
puts 'PASS v10 per-mode options, legacy normalization and unlimited scoring/admission'

session = fixture.session(options: {'mode' => 'lms', 'round_limit' => 5})
events = []
replay = game.replay(session, events, repository)
assert(replay.state.values_at(:round, :lives, :round_scores, :round_phase) == [1, [3, 3], [0, 0], :playing], 'Missing initial LMS state')
assert(replay.state[:teams].nil?, 'LMS has teams')
add = ->(action, value) do
  events << fixture.event(action, value, id: events.length + 1)
  replay = game.replay(session, events, repository)
end
add.call('dm_join', 'Carol')
assert(replay.state[:lives] == [3, 3, 0] && replay.state[:round_players] == [true, true, false], 'Late joiner entered current round')
3.times do |i|
  add.call('dm_kill', "#{i + 1}:0:1")
  assert(replay.state[:lives] == [3, 2 - i, 0], 'Accepted kill did not consume exactly one life')
end
assert(!replay.finished? && replay.state[:round_phase] == :playing, 'Kills prematurely sealed a round')
unchanged = Marshal.dump(replay)
bad = fixture.event('dm_kill', '4:0:1', id: 99)
assert(Marshal.dump(game.replay(session, events + [bad], repository)) == unchanged, 'Eliminated victim lost another life')
bad = fixture.event('dm_kill', '4:2:0', id: 99)
assert(game.replay(session, events + [bad], repository).state == replay.state, 'Waiting entrant scored')
add.call('dm_round_end', '1:3')
assert(replay.state.values_at(:round_phase, :round_winner, :round_scores) == [:intermission, 0, [1, 0, 0]], 'Round result incorrect')
assert(game.describe_event(events.last, repository, replay, 'Bob').join.include?('Alice won round 1'), 'Round result not announced')
invalid = [fixture.event('dm_round_end', '1:3', id: 98), fixture.event('dm_round_start', '3:3', id: 99),
  fixture.event('dm_kill', '4:1:0', id: 100), fixture.event('dm_round_start', '2:3', id: 101, author: 'Bob')]
assert(game.replay(session, events + invalid, repository).state == replay.state, 'Duplicate, stale or forged transition changed round')
add.call('dm_round_start', '2:3')
assert(replay.state.values_at(:round, :lives, :round_players, :round_scores) == [2, [3, 3, 3], [true, true, true], [1, 0, 0]], 'New round did not admit/reset every seat')
assert(game.describe_event(events.last, repository, replay, 'Bob').join.include?('Round 2 started'), 'New round not announced')
assert(game.replay(session, events, repository).state == replay.state, 'Round replay is not deterministic')
puts 'PASS v10 LMS life accounting, waiting entrant, sealed transitions, rejection and announcements'

session = fixture.session(options: {'mode' => 'lms', 'round_limit' => 5})
events = []
sequence = 0
5.times do |round|
  3.times do
    sequence += 1
    events << fixture.event('dm_kill', "#{sequence}:0:1", id: events.length + 1)
  end
  events << fixture.event('dm_round_end', "#{round + 1}:#{sequence}", id: events.length + 1)
  replay = game.replay(session, events, repository)
  assert(replay.finished? == (round == 4), 'Match ended at the wrong round limit')
  events << fixture.event('dm_round_start', "#{round + 2}:#{sequence}", id: events.length + 1) if round < 4
end
assert(replay.winner == 'Alice' && game.participant_scores(replay) == {'Alice' => 5, 'Bob' => 0}, 'LMS match winner/score incorrect')
assert(replay.history.count { |e| e.kind == :result } == 1, 'Match result duplicated')
assert(game.replay(session, events + [fixture.event('dm_round_start', '6:15', id: 100)], repository).state == replay.state, 'Finished match restarted')
events = []
3.times do |i|
  events << fixture.event('dm_kill', "#{i * 2 + 1}:0:1", id: events.length + 1)
  events << fixture.event('dm_kill', "#{i * 2 + 2}:1:0", id: events.length + 1)
end
events << fixture.event('dm_round_end', '1:6', id: events.length + 1)
draw = game.replay(session, events, repository)
assert(draw.state[:lives] == [0, 0] && draw.state[:round_winner].nil? && draw.state[:round_scores] == [0, 0], 'Simultaneous final kills did not draw')
assert(!draw.finished? && draw.history.last.text.include?('draw'), 'Draw awarded a match result')
puts 'PASS v10 LMS match win at limit and simultaneous-final-kill draw'
