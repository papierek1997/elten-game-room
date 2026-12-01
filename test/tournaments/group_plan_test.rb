require_relative '../support/assertions'
require_relative '../../lib/tournaments/group_plan'
include GameRoomTest::Assertions
T = GameRoomTournaments
roster = %w[a b c d e f g]
options = {participants: roster, group_count: 2, places_per_group: 1,
  players_per_match: 2, pairing: 'all_combinations', rematch: false}
plan = T::GroupPlan.build(**options)
assert_equal([%w[a c e g], %w[b d f]], plan['groups'].map { |group| group['units'] })
assert_equal(9, plan['match_count'])
assert_equal(2, plan['qualification_places'])
assert_equal(false, plan['dispatch_allowed'])
ids = plan['groups'].flat_map { |group| group['matches'].map { |match| match['id'] } }
assert_equal(ids.size, ids.uniq.size)
plan['groups'].each do |group|
  results = group['matches'].map { |match| match.slice('id', 'participants').merge('winners' => [match['participants'].first]) }
  outcome = T::GroupQualification.calculate(units: group['units'], matches: group['matches'],
    results: results, places: group['places'])
  assert_equal('ready', outcome['state'])
  assert_equal([group['units'].first], outcome['qualified'])
end
assert_equal(18, T::GroupPlan.build(**options.merge(rematch: true))['match_count'])
# AUTO changes group sizes and advancement, not the round-robin/rematch rule.
[8, 20].product(%w[all_combinations balanced_cycle], [false, true]).each do |size, pairing, rematch|
  automatic = T::GroupPlan.build(**options.merge(participants: (1..size).map { |i| "p#{i}" },
    advancement: T::GroupAdvancement::AUTOMATIC, pairing: pairing, rematch: rematch))
  assert_equal(size <= 16 ? 2 : 4, automatic['groups'].size)
  automatic['groups'].each do |group|
    expected_pairs = group['units'].combination(2).map(&:sort).sort
    assert_equal(rematch ? [1, 2] : [1], group['matches'].map { |match| match['leg'] }.uniq.sort)
    group['matches'].group_by { |match| match['leg'] }.each_value do |leg|
      assert_equal(expected_pairs, leg.map { |match| match['participants'].sort }.sort)
    end
  end
end
assert_equal(plan, T::GroupPlan.build(**options))
assert(plan.frozen? && plan['groups'].first['units'].frozen?, 'immutable plan')
assert_equal(%w[a b c d e f g], roster)
assert_raises(T::LeaguePlan::Invalid) { T::GroupPlan.build(**options.merge(group_count: 4)) }
assert_raises(T::LeaguePlan::Invalid) { T::GroupPlan.build(**options.merge(places_per_group: 4)) }
assert_raises(T::LeaguePlan::Invalid) { T::GroupPlan.build(**options.merge(participants: %w[a A c d])) }
assert_raises(T::LeaguePlan::Invalid) { T::GroupPlan.build(**options.merge(participants: ["\xFF".force_encoding('UTF-8'), 'b', 'c', 'd'])) }
assert_raises(T::LeaguePlan::Invalid) { T::GroupPlan.build(**options.merge(participants: ['bad\nname', 'b', 'c', 'd'].map { |s| s.gsub('\\n', "\n") })) }
assert_raises(T::LeaguePlan::Invalid) { T::GroupPlan.build(**options.merge(participants: (1..48).map { |i| "p#{i}" })) }
multi = T::GroupPlan.build(**options.merge(participants: (1..12).map { |i| "team#{i}" },
  players_per_match: 3, pairing: 'balanced_cycle'))
assert_equal(12, multi['match_count'])
assert(multi['groups'].all? { |group| group['matches'].all? { |match| match['participants'].size == 3 } }, 'multiplayer groups')
# The form only counts. Check that it exactly mirrors playing the chosen
# format, including uneven groups, return legs and the publication cap.
[7, 9, 16, 24].product([nil, T::GroupAdvancement::AUTOMATIC, T::GroupAdvancement::COMPACT],
  %w[all_combinations balanced_cycle], [false, true], [2, 3]).each do |size, policy, pairing, rematch, seats|
  config = options.except(:participants).merge(advancement: policy, pairing: pairing, rematch: rematch, players_per_match: seats)
  begin
    reference = T::GroupPlan.build(**config, participants: Array.new(size) { |i| "player-#{i}" })
  rescue T::LeaguePlan::Invalid => error
    assert_equal(error.code, assert_raises(T::LeaguePlan::Invalid) { T::GroupPlan.match_count(**config, participant_count: size) }.code)
    next
  end
  expected = reference['groups'].sum { |group| group.fetch('matches').size }
  assert_equal(expected, T::GroupPlan.match_count(**config, participant_count: size, limit: expected))
  assert_raises(T::LeaguePlan::Invalid) { T::GroupPlan.match_count(**config, participant_count: size, limit: expected-1) }
end
require_relative '../../lib/tournaments/server_capacity'
require_relative '../../games/catalog'
settings = {'participant_limit'=>44, 'format'=>'groups_knockout', 'players_per_match'=>2,
  'game_options'=>{}, 'pairing'=>'all_combinations', 'rematch'=>false,
  'group_advancement'=>T::GroupAdvancement::AUTOMATIC}
builds = 0
watch_builds = TracePoint.new(:call) do |call|
  builds += 1 if call.method_id == :build && [T::LeaguePlan, T::GroupPlan].include?(call.self)
end
watch_builds.enable do
  assert(T::ServerCapacity.validate!(registry: GameRoomGames::CATALOG, game_id: 'tic_tac_toe', settings: settings))
  error = assert_raises(T::Publication::Invalid) do
    T::ServerCapacity.validate!(registry: GameRoomGames::CATALOG, game_id: 'tic_tac_toe', settings: settings.merge('participant_limit'=>64))
  end
  assert_equal(:server_match_capacity, error.code)
end
assert_equal(0, builds, 'The setup form constructed temporary matches to count them')
puts 'PASS group plan: bounded cyclic distribution, shared league planner, return legs and qualification'
