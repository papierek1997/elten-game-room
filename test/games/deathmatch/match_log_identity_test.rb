require 'tmpdir'
require_relative '../../support/deathmatch_match_log'
include DeathmatchMatchLogTest
T = DeathmatchMatchLogTest

module MatchLogIdentityTest
  def self.replay(events)
    replay = T.replay(events.map { |event| event.merge('__id' => event['__id'] || event['id']) })
    replay.accepted_events = events
    replay
  end

  def self.host(seq = 1)
    {'killer' => 0, 'victim' => 1, 'weapon' => seq, 'observed_seconds' => 2.0,
      'life_damage' => {'0' => 100}, 'damage_sources' => {'0' => 1.5},
      'victim_health_before' => 100, 'victim_health_after' => 0}
  end

  def self.setup
    storage = T::Storage.new
    recorder = T.recorder(storage, clock: -> { 4.0 })
    recorder.observe(T.replay, owner: 'Alice', host: true)
    events = [T.event('dm_kill', '1:0:1', 1), T.event('dm_kill', '2:0:1', 2)]
    events.each_with_index { |event, index| recorder.instance_variable_get(:@pending)[index + 1] = host(index + 1) }
    recorder.observe(replay(events), owner: 'Alice', host: true)
    [recorder, storage, events]
  end
end

recorder, storage, events = MatchLogIdentityTest.setup
before = storage.scheduled.last
old_bytes = JSON.generate(before)
events[0]['created_at'] += 10
recorder.observe(MatchLogIdentityTest.replay(events), owner: 'Alice', host: true)
after = storage.scheduled.last
assert(!after.dig('coverage', 'replay_changed'), 'In-place server timestamp correction changed event identity')
assert(after['events'][0].values_at('created_at', 'match_seconds') == [1011, 11], 'Corrected server time was not refreshed')
assert(after['events'][0]['observed_seconds'] == before['events'][0]['observed_seconds'], 'Correction lost the live observation')
assert(after['events'][0]['host'].equal?(before['events'][0]['host']), 'Correction recopied or lost immutable host details')
assert(after['events'][1].equal?(before['events'][1]), 'Correction recopied an unchanged row')
assert(JSON.generate(before) == old_bytes && after['events'][0].frozen?, 'Correction mutated a queued snapshot')
scheduled = storage.scheduled.length
100.times do
  metadata = Marshal.load(Marshal.dump(events))
  metadata.each { |event| event['id'] = event.delete('__id'); event['__authority_user'] = 'Alice'; event['__stack_sequence'] = 17 }
  recorder.observe(MatchLogIdentityTest.replay(metadata), owner: 'Alice', host: true)
end
assert(storage.scheduled.length == scheduled, 'Equivalent projections duplicated events or scheduled another snapshot')
events[0].delete('created_at')
recorder.observe(MatchLogIdentityTest.replay(events), owner: 'Alice', host: true)
assert(!storage.scheduled.last['events'][0].key?('created_at') && !storage.scheduled.last['events'][0].key?('match_seconds'),
  'Unavailable corrected time retained an obsolete timestamp')
recorder.close
puts 'PASS stable identities, in-place/metadata corrections, id aliases, immutable shared snapshots and duplicate replay delivery'

mutations = {
  'value' => ->(rows) { rows[0]['value'].replace('1:1:0') },
  'actor' => ->(rows) { rows[0]['actor'] = 'Bob' },
  'id' => ->(rows) { rows[0]['__id'] = 99 },
  'action' => ->(rows) { rows[0]['action'] = 'dm_score_reset'; rows[0]['value'] = '1:1' },
  'shortening' => ->(rows) { rows.pop },
  'order' => ->(rows) { rows.reverse! }
}
root = File.expand_path('../../../tmp', __dir__)
FileUtils.mkdir_p(root)
mutations.each do |label, change|
  recorder, storage, events = MatchLogIdentityTest.setup
  previous = storage.scheduled.last
  previous_bytes = JSON.generate(previous)
  change.call(events)
  recorder.instance_variable_get(:@pending)[1] = MatchLogIdentityTest.host
  recorder.observe(MatchLogIdentityTest.replay(events), owner: 'Alice', host: true)
  recorder.close
  current = storage.last
  assert(current.dig('coverage', 'replay_changed'), "Real #{label} change did not invalidate the accepted prefix")
  current['events'].each do |row|
    prior = previous['events'].find { |old| old.values_at('event_id', 'actor', 'action', 'value') == row.values_at('event_id', 'actor', 'action', 'value') }
    if prior
      assert(row.values_at('host', 'observed_seconds') == prior.values_at('host', 'observed_seconds'), "Real #{label} change lost unchanged live evidence")
    else
      assert(!row['host'] && row['observed_seconds'].nil?, "Real #{label} change borrowed mismatched live evidence")
    end
  end
  assert(JSON.generate(previous) == previous_bytes, "Real #{label} change mutated a queued snapshot")
  if %w[value actor id action].include?(label)
    Dir.mktmpdir('match-log-identity-', root) do |directory|
      writer = GameRoomDeathmatch::MatchLogStorage.new(Struct.new(:data_path).new(directory))
      writer.send(:write, JSON.parse(JSON.generate(previous)))
      writer.send(:write, JSON.parse(JSON.generate(current)))
      persisted = JSON.parse(File.binread(writer.path))
      assert(!persisted['events'].first['host'], "Disk merge borrowed host evidence after #{label} changed")
    end
  end
end
puts 'PASS actual action/value/actor/id changes, shortening and reordering retain warnings without borrowing mismatched host evidence'

recorder, storage, events = MatchLogIdentityTest.setup
initial = storage.scheduled.last
removed = events.pop
recorder.observe(MatchLogIdentityTest.replay(events), owner: 'Alice', host: true)
events << removed
recorder.observe(MatchLogIdentityTest.replay(events), owner: 'Alice', host: true)
recorder.close
assert(storage.last['events'] == initial['events'], 'Removed and re-appended events lost live evidence')
assert(storage.last.dig('coverage', 'replay_changed'), 'Restoring the original prefix hid the earlier removal')
puts 'PASS removed and re-appended identical events retain host details and original live observation times'

recorder, storage, events = MatchLogIdentityTest.setup
recorder.instance_variable_get(:@pending)[3] = MatchLogIdentityTest.host(3)
events.reverse!
events << T.event('dm_kill', '3:0:1', 3)
recorder.observe(MatchLogIdentityTest.replay(events), owner: 'Alice', host: true)
recorder.close
assert(storage.last.dig('coverage', 'replay_changed') && storage.last['events'].last.dig('host', 'weapon') == 3,
  'Rebuilding a changed prefix discarded pending evidence for a new kill')
puts 'PASS a genuine rebuild preserves pending host evidence for newly accepted kills'

storage = T::Storage.new
recorder = T.recorder(storage)
events = [T.event('dm_kill', '1:0:1', 1)]
recorder.observe(T.replay(events), owner: 'Alice', host: true)
events = [events.first.merge('created_at' => 1008)]
recorder.observe(T.replay(events), owner: 'Alice', host: true)
recorder.close
assert(storage.last.dig('coverage', 'live_from_start') == false, 'Late logging acquired from-start coverage')
assert(storage.last['events'].first['observed_seconds'].nil? && !storage.last['events'].first['host'], 'Correction fabricated historical evidence')
assert(!storage.last.dig('coverage', 'replay_changed'), 'Late historical metadata correction changed accepted history')
assert(GameRoomDeathmatch::MatchLogReport.new(storage.last).text.include?('Logging started during the match'), 'Late logging warning disappeared')
puts 'PASS late logging remains historical and retains its separate coverage warning'

storage = T::Storage.new
recorder = T.recorder(storage)
session = T.session
session['options'] = JSON.generate('mode' => 'deathmatch', 'frag_limit' => 10)
recorder.observe(T.replay([], session: session), owner: 'Alice', host: false)
events = (1..10).map { |seq| T.event('dm_kill', "#{seq}:0:1", seq) }
recorder.observe(T.replay(events, session: session), owner: 'Alice', host: false)
assert(storage.documents.length == 1 && storage.last.dig('final', 'finished'), 'Fixture did not finish the match')
events.last['created_at'] += 5
recorder.observe(T.replay(events, session: session), owner: 'Alice', host: false)
assert(storage.documents.length == 2 && storage.last.dig('header', 'match_duration_seconds') == 15,
  'Finished-match time correction was not submitted before close')
assert(!storage.last.dig('coverage', 'replay_changed'), 'Final confirmation changed event identity')
recorder.observe(T.replay(events, session: session), owner: 'Alice', host: false)
assert(storage.documents.length == 2, 'Unchanged finished replay flushed twice')
recorder.close
puts 'PASS final server time correction is persisted without waiting for close or repeating an unchanged flush'

recorder, storage, events = MatchLogIdentityTest.setup
row = T.event('unrelated', '', 3)
events.insert(1, row)
recorder.observe(MatchLogIdentityTest.replay(events), owner: 'Alice', host: true)
events.last['created_at'] += 3
recorder.observe(MatchLogIdentityTest.replay(events), owner: 'Alice', host: true)
recorder.close
assert(storage.last['events'].map { |entry| entry['event_id'] } == [1, 2] && storage.last['events'].last['match_seconds'] == 5,
  'Filtered non-Deathmatch events displaced a corrected row')
puts 'PASS corrected row indexing with filtered non-game events'
