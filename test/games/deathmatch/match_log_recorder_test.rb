require_relative '../../support/deathmatch_match_log'
require_relative '../../../lib/deathmatch/engine'
include DeathmatchMatchLogTest
T = DeathmatchMatchLogTest
storage = T::Storage.new
now = 0.0
recorder = T.recorder(storage, clock: -> { now })
observe = ->(replay) { recorder.observe(replay, owner: 'Alice', host: true) }
observe.call(T.replay)
engine = GameRoomDeathmatch::Engine.new(player_count: 2)
recorder.attach_engine(engine)
engine.players.each { |player| player.shield_left = 0 }
engine.send(:damage, 0, 1, 30)
engine.send(:damage, 0, 1, 70)
assert(engine.drain_kills == [{id: 1, killer: 0, victim: 1}], 'Observer changed engine kill format')
assert(storage.documents.empty?, 'Damage must not write to disk')
now = 5.0
kill = T.event('dm_kill', '1:0:1', 1)
replay = T.replay([kill, T.event('dm_kill', '3:0:1', 2)])
observe.call(replay)
recorder.close
log = storage.last
assert(log['events'].length == 1 && log['events'][0]['seq'] == 1, 'Only accepted replay events belong in the log')
extra = log['events'][0].fetch('host')
assert(extra['victim_health_before'] == 70 && extra['victim_health_after'] == 0, 'Lethal health evidence is wrong')
assert(extra['weapon'] == 0 && extra['life_damage'] == {'0' => 100}, 'Weapon or damage contributions are missing')
assert(extra['damage_sources'] == {'0' => 0.0}, 'Last-hit timestamps are preserved separately from damage totals')
assert(log['host_observations'].values.first.values_at('dealt', 'taken').map(&:sum) == [100, 100], 'Host damage totals differ')
assert(log['events'][0]['match_seconds'] == 1 && log['header']['started_at'], 'Server start/event time is not used')
assert(log['events'][0]['observed_seconds'] == 5.0, 'First live event was incorrectly marked as historical')
assert(log['header']['ended_at'] && log['final'].key?('winner'), 'End time and final winner are mandatory')
assert(GameRoomDeathmatch::MatchLogAudit.new(log).findings.empty?, 'Clean engine/replay evidence failed audit')
assert(engine.match_log.nil?, 'Closing did not detach the passive observer')
kill['value'] = 'tampered'
assert(log['events'][0]['value'] == '1:0:1', 'Flush retained mutable replay strings')

lms_storage = T::Storage.new
lms_recorder = T.recorder(lms_storage)
lms_recorder.observe(T.replay(mode: 'lms'), owner: 'Alice', host: false)
events = (1..3).map { |seq| T.event('dm_kill', "#{seq}:0:1", seq) } + [T.event('dm_round_end', '1:3', 4)]
lms_replay = T.replay(events, mode: 'lms')
lms_recorder.observe(lms_replay, owner: 'Alice', host: false)
assert(lms_storage.documents.length == 1 && lms_storage.last['header']['flush_reason'] == 'round_end', 'LMS round end did not flush')
100.times { lms_recorder.observe(lms_replay, owner: 'Alice', host: false) }
assert(lms_storage.documents.length == 1, 'An unchanged replay flushed repeatedly')
assert(lms_storage.last['events'].none? { |event| event['host'] } && lms_storage.last['host_observations'].empty?, 'Guest invented host evidence')
assert(GameRoomDeathmatch::MatchLogAudit.new(lms_storage.last).findings.empty?, 'Clean LMS replay failed audit')
(2..5).each do |round|
  events << T.event('dm_round_start', "#{round}:#{(round - 1) * 3}", events.length + 1)
  ((round - 1) * 3 + 1..round * 3).each { |seq| events << T.event('dm_kill', "#{seq}:0:1", events.length + 1) }
  events << T.event('dm_round_end', "#{round}:#{round * 3}", events.length + 1)
end
lms_recorder.observe(T.replay(events, mode: 'lms'), owner: 'Alice', host: false)
assert(lms_storage.last['header']['flush_reason'] == 'finished' && lms_storage.last['final']['winner'] == 'Alice', 'Match end was not saved')

bounded_storage = T::Storage.new
bounded = T.recorder(bounded_storage)
large = T.replay
large.accepted_events = (1..5100).map { |seq| T.event('dm_kill', "#{seq}:0:1", seq) }
bounded.observe(large, owner: 'Alice', host: false)
bounded.close
assert(bounded_storage.last['events'].length == 5000 && bounded_storage.last.dig('coverage', 'event_cap_hit'), 'Event memory is not bounded')
assert(bounded.instance_variable_get(:@last_events).length == 5000, 'Deduplication retained an unlimited history')
assert(bounded_storage.scheduled.last.dig('coverage', 'event_cap_hit'), 'The periodic snapshot lost the truncation marker')
incremental_storage = T::Storage.new
incremental = T.recorder(incremental_storage)
at_limit = T.replay
at_limit.accepted_events = large.accepted_events.first(5000)
incremental.observe(at_limit, owner: 'Alice', host: false)
incremental.observe(large, owner: 'Alice', host: false)
assert(incremental_storage.scheduled.length == 2 && incremental_storage.scheduled.last.dig('coverage', 'event_cap_hit'), 'Events beyond the cap must refresh final counters and incomplete coverage')
incremental.observe(large, owner: 'Alice', host: false)
assert(incremental_storage.scheduled.length == 2, 'A capped unchanged replay rescheduled a write')
incremental.close
puts 'PASS accepted replay, host details, server times, deep copies, guest coverage, round/end/close flush and event cap'

seats = T.session(players: %w[Alice Bob Carol])
seats['options'] = JSON.generate(JSON.parse(seats['options']).merge('deathmatch_professions' => 1))
events = [T.event('dm_leave', '0:1:Bob', 1), T.event('dm_join', JSON.generate([1, 1, 'Dora']), 2),
  T.event('dm_score_reset', '2:1', 3), T.event('dm_profession', JSON.generate([1, '2:1', 'Dora', 'mercenary']), 4)]
storage = T::Storage.new
recorder = GameRoomDeathmatch::MatchLog.new(program: Object.new, match_id: 'b' * 24, viewer: 'Alice',
  initial_players: seats['__players'], clock: -> { 0.0 }, storage: storage)
recorder.observe(T.replay(events, session: seats), owner: 'Alice', host: false)
recorder.close
assert(storage.last['events'].map { |row| row['action'] } == %w[dm_leave dm_join dm_score_reset dm_profession], 'Seat and profession events were lost')
assert(storage.last['roster'][1].values_at('name', 'profession') == %w[Dora mercenary], 'Current roster metadata differs')
assert(GameRoomDeathmatch::MatchLogAudit.new(storage.last).findings.empty?, 'Seat transitions caused a false audit failure')
bot_storage = T::Storage.new
bot_log = T.recorder(bot_storage)
bot_log.observe(T.replay([T.event('dm_bot', '0:1:Bob', 1)]), owner: 'Alice', host: false)
bot_log.close
assert(bot_storage.last['roster'][1].values_at('bot', 'bot_level', 'profession') == [true, 'hard', 'soldier'], 'Replacement bot metadata differs')
assert(bot_storage.last['events'].first['action'] == 'dm_bot', 'Bot replacement event was lost')
legacy_storage = T::Storage.new
legacy = T.recorder(legacy_storage)
legacy.observe(T.replay([T.event('dm_join', 'Carol', 1), T.event('dm_join', 'Dora', 2)]), owner: 'Alice', host: false)
legacy.close
assert(legacy_storage.last['events'].map { |row| row['seat'] } == [2, 3], 'Legacy joins reused a seat')
puts 'PASS accepted departures, joins, bot replacement, score resets, professions and legacy join seats'
