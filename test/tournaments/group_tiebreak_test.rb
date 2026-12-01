require_relative '../support/assertions'
require_relative '../../lib/tournaments/group_stage'
require_relative '../../lib/tournaments/group_tiebreak'
include GameRoomTest::Assertions
T = GameRoomTournaments
config = {participants: %w[a b c d e f g h i], group_count: nil, places_per_group: nil,
  players_per_match: 2, pairing: 'all_combinations', rematch: false, advancement: T::GroupAdvancement::COMPACT}
plan = T::GroupPlan.build(**config)
groups_results = plan['groups'].map do |group|
  group['matches'].map { |m| m.slice('id','participants').merge('winners'=>[]) }
end
stage = T::GroupStage.calculate(configuration: config, results: groups_results.flatten(1))
groups = stage['groups'].map { |group| group.slice('id','units','places','qualification') }
snapshot = {'policy'=>config[:advancement], 'groups'=>groups, 'results_by_group'=>groups_results, 'wildcard_order'=>{}}
original = Marshal.dump(snapshot)
first = T::GroupTiebreak.build(snapshot: snapshot, attempt: 1)
assert_equal(9, first['matches'].size)
results = first['matches'].map { |m| m.merge('winners'=>[m['participants'].first]) }
partial = T::GroupTiebreak.progress(plan: first, results: results.drop(1))
assert_equal('awaiting_results', partial['state'])
after = T::GroupTiebreak.progress(plan: first, results: results)
assert_equal('seeding_tie_requires_resolution', after['state'])
second = T::GroupTiebreak.build(snapshot: after['snapshot'], attempt: 2)
assert_equal(3, second['matches'].size)
assert(second['qualification']['tasks'].all? { |task| task['group'].nil? }, 'Unexpected group replay after internal ties resolved')
drawn = second['matches'].map { |m| m.merge('winners'=>[]) }
again = T::GroupTiebreak.progress(plan: second, results: drawn)
assert_equal('seeding_tie_requires_resolution', again['state'])
third = T::GroupTiebreak.build(snapshot: again['snapshot'], attempt: 3)
assert_equal(3, third['matches'].size)
decisive = third['matches'].map { |m| m.merge('winners'=>[m['participants'].first]) }
done = T::GroupTiebreak.progress(plan: third, results: decisive)
assert_equal('ready_knockout', done['state'])
assert_equal(4, done['projection']['qualified'].size)
assert(done['projection']['groups'].flat_map { |g| g['qualification']['standings'] }.all? { |r| r['points'] == 2 && r['played'] == 2 }, 'Extra games changed original group points')
assert_equal(original, Marshal.dump(snapshot))

# Six third-place players contest four wildcards. The repeat is only for
# fourth, and must not displace any of the three already qualifying players.
large = config.merge(participants: (1..24).map { |i| format('player%02d', i) })
groups = T::GroupPlan.build(**large).fetch('groups')
group_results = groups.map do |g|
  g['matches'].map do |m|
    win = m['participants'].min_by { |u| g['units'].index(u) }
    m.slice('id','participants').merge('winners' => [win])
  end
end
stage = T::GroupStage.calculate(configuration: large, results: group_results.flatten(1))
seed = T::GroupTiebreak.snapshot(summary: {'groups' => stage['groups'], 'group_results' => group_results},
  candidate: {'group_advancement' => large[:advancement]})
first = T::GroupTiebreak.build(snapshot: seed, attempt: 1)
wildcards = first.fetch('seeds')
ranks = wildcards.zip([1, 2, 3, 4, 4, 6]).to_h
results = first['matches'].map do |m|
  sides = m['participants'].group_by { |p| ranks.fetch(p) }
  m.merge('winners' => sides.size == 1 ? [] : sides.min_by(&:first).last)
end
middle = T::GroupTiebreak.progress(plan: first, results: results)
assert_equal(ranks, middle['snapshot']['wildcard_order'])
second = T::GroupTiebreak.build(snapshot: middle['snapshot'], attempt: 2)
assert_equal([wildcards[3,2]], second['matches'].map { |m| m['participants'].sort })
tie = T::GroupTiebreak.progress(plan: second, results: second['matches'].map { |m| m.merge('winners' => []) })
assert_equal(ranks, tie['snapshot']['wildcard_order'])
third = T::GroupTiebreak.build(snapshot: tie['snapshot'], attempt: 3)
cold = T::GroupTiebreak.from_metadata(JSON.parse(JSON.generate(third.slice('round','seeds','players_per_match','generation','qualification'))))
wildcards[3,2].each do |winner|
  final = T::GroupTiebreak.progress(plan: cold, results: cold['matches'].map { |m| m.merge('winners' => [winner]) })
  assert_equal('ready_knockout', final['state'])
  directly_qualified = groups.flat_map { |g| g['units'].first(2) }
  assert_equal((wildcards.first(3) + [winner]).sort, (final['projection']['qualified'] - directly_qualified).sort)
  assert_equal(seed['groups'], final['snapshot']['groups'])
end
puts 'PASS group tiebreaks: three-way group ties, best runner-up, repeated drawn extra round, four qualifiers and unchanged original scores'
