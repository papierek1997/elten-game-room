require_relative '../../../lib/deathmatch/match_log_report'

def assert(condition, message)
  raise message unless condition
end

log = {
  'header' => {'mode' => 'deathmatch', 'duration_seconds' => 1200},
  'roster' => [{'seat' => 0, 'name' => 'Alice'}, {'seat' => 1, 'name' => 'Bob'}],
  'events' => (1..100).map { |seq| {'action' => 'dm_kill', 'seq' => seq, 'killer' => 0, 'victim' => 1} },
  'final' => {'scores' => [100, 0], 'deaths' => [0, 0]},
  'coverage' => {'complete_replay' => true, 'live_from_start' => true}
}
report = GameRoomDeathmatch::MatchLogReport.new(log).text
assert(report.include?('OK: Seat 1, Alice: kills 100, deaths 0.'), 'Report summaries must use one-based seats without shifting scores')
assert(report.include?('OK: Seat 2, Bob: kills 0, deaths 0.'), 'Second report seat must be two')
assert(report.include?('PROBLEM: Final deaths differ from events since the last seat reset; seat 2;'), 'Audit findings must use one-based seats')
assert(report.include?('WARNING: Seat 1: at least 100 kills'), 'Suspicion warnings must use one-based seats')
assert(report.include?('seat -;') && !report.match?(/seat 0\b/i), 'Non-seat audit markers must be preserved, not turned into seat zero')
assert(log['roster'].map { |row| row['seat'] } == [0, 1] && log['events'].first['killer'] == 0, 'Presentation changed raw JSON seats')
assert(report.include?('PROBLEM:'), '100 kills with no victim deaths must fail consistency checks')
assert(report.include?('WARNING:'), '100 kills without dying in a long match must be suspicious, not proof')
puts 'PASS match log synthetic 100 kills / missing deaths'

def copy(value); Marshal.load(Marshal.dump(value)); end
def codes(log); GameRoomDeathmatch::MatchLogAudit.new(log).findings.map { |row| row['code'] }; end
clean = copy(log)
clean['final']['deaths'] = [0, 100]
assert(codes(clean).empty?, '100/0 alone is not a contradiction')
assert(GameRoomDeathmatch::MatchLogReport.new(clean).text.include?('not proof'), 'Suspicion must not claim a gameplay bug')
bad = copy(clean)
bad['final']['scores'][0] = 99
assert(codes(bad).include?('score'), 'Per-seat scores are checked')
bad['final']['deaths'][1] = 99
assert((%w[deaths total_deaths] - codes(bad)).empty?, 'Per-seat and total deaths are checked')
%w[dead_victim dead_killer self_kill sequence].each do |code|
  bad = copy(clean)
  event = bad['events'].first
  event['host'] = {'victim_health_before' => 7, 'killer_health' => 100}
  case code
  when 'dead_victim' then event['host']['victim_health_before'] = 0
  when 'dead_killer' then event['host']['killer_health'] = 0
  when 'self_kill' then event['victim'] = 0
  when 'sequence' then event['seq'] = 2
  end
  assert(codes(bad).include?(code), "Missing consistency check: #{code}")
end
bad = copy(clean)
bad['events'][1]['seq'] = 1
assert(codes(bad).include?('sequence'), 'Duplicate kill sequence is detected')
fast = copy(clean)
fast['final']['scores'][0] = 400
fast['header']['duration_seconds'] = 600
assert(GameRoomDeathmatch::MatchLogReport.new(fast).text.include?('30 kills per minute'), 'Rate suspicion is reported')
assert(GameRoomDeathmatch::MatchLogReport.new(fast).text.include?('WARNING: Seat 1: more than 30 kills'), 'Rate warning must use one-based seats')
invalid = copy(clean)
invalid['events'].first['victim'] = 8
assert(GameRoomDeathmatch::MatchLogReport.new(invalid).text.include?('Invalid seat; seat 1,9;'), 'Invalid-seat pairs must convert each numeric seat')

lms = copy(clean)
lms['header']['mode'] = 'lms'
lms['events'] = clean['events'].first(3) + [{'action' => 'dm_round_end', 'round' => 1}, {'action' => 'dm_round_start', 'round' => 2}]
lms['final'] = {'scores' => [3, 0], 'deaths' => [0, 3], 'lives' => [3, 3], 'round_scores' => [1, 0], 'round' => 2}
assert(codes(lms).empty?, 'A clean two-round LMS trace is consistent')
%w[negative_lives lives round_score round_count eliminated round_phase].each do |code|
  bad = copy(lms)
  case code
  when 'negative_lives' then bad['final']['lives'][1] = -1
  when 'lives' then bad['final']['lives'][1] = 2
  when 'round_score' then bad['final']['round_scores'][0] = 2
  when 'round_count' then bad['final']['round'] = 3
  when 'eliminated' then bad['events'].insert(3, clean['events'][3])
  when 'round_phase' then bad['events'].insert(4, clean['events'][3])
  end
  assert(codes(bad).include?(code), "Missing LMS consistency check: #{code}")
end
reset = copy(clean)
reset['events'] += [{'action' => 'dm_leave', 'seat' => 1}, {'action' => 'dm_join', 'seat' => 1}, {'action' => 'dm_score_reset', 'seat' => 0}]
reset['final'] = {'scores' => [0, 0], 'deaths' => [0, 0]}
assert(codes(reset).empty?, 'Seat resets must not produce false totals mismatches')
partial = copy(log)
partial['coverage']['event_cap_hit'] = true
assert(!codes(partial).include?('deaths'), 'Capped logs must not assert absent events are missing deaths')
puts 'PASS clean logs, all consistency checks, reset accounting, incomplete coverage and statistical warnings'
