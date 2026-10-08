require 'tmpdir'
require 'timeout'
require_relative '../../support/deathmatch_match_log'
include DeathmatchMatchLogTest
T = DeathmatchMatchLogTest

storage = T::Storage.new
recorder = T.recorder(storage)
copied_bytes = []
recorder.define_singleton_method(:copy) do |value|
  result = super(value)
  copied_bytes << JSON.generate(value).bytesize
  result
end
replay = T.replay
replay.accepted_events = [T.event('dm_kill', '1:0:1', 1)]
recorder.observe(replay, owner: 'Alice', host: true)
small_copy_bytes = copied_bytes.sum
replay.accepted_events = (1...5000).map { |seq| T.event('dm_kill', "#{seq}:0:1", seq) }
recorder.observe(replay, owner: 'Alice', host: true)
previous = storage.scheduled.last
copied_bytes.clear
host = {'weapon' => 0, 'killer' => 0, 'victim' => 1,
  'life_damage' => {'0' => 100}, 'damage_sources' => {'0' => 20.0}}
recorder.instance_variable_get(:@pending)[5000] = host
replay.accepted_events << T.event('dm_kill', '5000:0:1', 5000)
recorder.observe(replay, owner: 'Alice', host: true)
large_copy_bytes = copied_bytes.sum
assert(large_copy_bytes <= small_copy_bytes + 1024,
  "A new kill recopied the accumulated history: #{large_copy_bytes} bytes versus #{small_copy_bytes} for one event")
current = storage.scheduled.last
assert(current['events'].length == 5000 && previous['events'].length == 4999, 'Appending changed a queued event list')
assert(current['events'].first.equal?(previous['events'].first), 'Unchanged records were recopied instead of shared')
row = current['events'].last
copied_bytes.clear
replay.accepted_events.last['created_at'] += 1
recorder.observe(replay, owner: 'Alice', host: true)
corrected = storage.scheduled.last
assert(copied_bytes.sum <= small_copy_bytes + 1024, 'Timestamp correction recopied accumulated history')
assert(corrected['events'].first.equal?(current['events'].first) && corrected['events'].last['host'].equal?(row['host']),
  'Timestamp correction did not share immutable rows and host details')
assert(corrected['events'].last['match_seconds'] == 5001 && current['events'].last['match_seconds'] == 5000,
  'Timestamp correction mutated the previous queued snapshot')
assert(row.frozen? && row['value'].frozen? && row['host'].frozen? && row['host']['life_damage'].frozen?,
  'Shared records must be deeply immutable')
replay.accepted_events.last['value'].replace('tampered')
host['life_damage']['0'] = 0
assert(row['value'] == '5000:0:1' && row['host']['life_damage']['0'] == 100,
  'Frozen records still borrowed mutable replay or engine data')
replay = T.replay([T.event('dm_kill', '1:1:0', 6000)])
recorder.observe(replay, owner: 'Bob', host: false)
assert(storage.scheduled.last['events'].length == 1 && storage.scheduled.last['coverage']['replay_changed'],
  'Replacing the replay did not rebuild its event list')
assert(current['events'].length == 5000 && current['header']['owner'] == 'Alice' &&
  !current['coverage']['replay_changed'], 'A replay reset mutated an older queued snapshot')
assert(recorder.instance_variable_get(:@recorded_events).length == 5000, 'Evidence retained across rebuilds is not bounded')
recorder.close
puts "PASS bounded per-kill copy at 5000 events (#{large_copy_bytes} bytes), immutable shared records and replay reset isolation"

class PausedSnapshotStorage < GameRoomDeathmatch::MatchLogStorage
  attr_reader :started, :release

  def initialize(program)
    @started, @release = Queue.new, Queue.new
    super
  end

  private

  def write(document)
    @started << [document, Thread.current, @mutex.owned?]
    @release.pop
    super
  end
end

FileUtils.mkdir_p(File.expand_path('../../../tmp', __dir__))
Dir.mktmpdir('match-log-snapshot-', File.expand_path('../../../tmp', __dir__)) do |root|
  storage = PausedSnapshotStorage.new(Struct.new(:data_path).new(root))
  recorder = T.recorder(storage)
  guest = nil
  events = [T.event('dm_kill', '1:0:1', 1)]
  recorder.instance_variable_get(:@pending)[1] = {'killer' => 0, 'victim' => 1,
    'life_damage' => {'0' => 100}, 'damage_sources' => {'0' => 20.0}}
  begin
    recorder.observe(T.replay(events), owner: 'Alice', host: true)
    recorder.flush('round_end')
    document, thread, locked = Timeout.timeout(5) { storage.started.pop }
    row = recorder.instance_variable_get(:@document)['events'].first
    assert(thread != Thread.current && !locked, 'Snapshot serialization or writing holds the game thread or queue lock')
    assert(!document['events'].first.equal?(row) && !document['events'].first['host'].equal?(row['host']) &&
      !document['events'].first.frozen?, 'Writer did not acquire its own mutable event data')
    events << T.event('dm_kill', '2:0:1', 2)
    recorder.observe(T.replay(events), owner: 'Bob', host: false)
    recorder.close
    assert(document['events'].length == 1 && document['final']['scores'][0] == 1 && document['header']['owner'] == 'Alice',
      'A game-thread update changed the snapshot while the writer was using it')
    storage.release << true
    latest = Timeout.timeout(5) { storage.started.pop }.first
    assert(latest['events'].length == 2 && latest['final']['scores'][0] == 2 && latest['header']['owner'] == 'Bob',
      'Updates during an active write were lost')
    storage.release << true
    Timeout.timeout(5) { storage.wait }
    assert(storage.error.nil?, "Concurrent snapshot write failed: #{storage.error}")
    guest = T.recorder(storage)
    guest.observe(T.replay(events), owner: 'Bob', host: false)
    guest.close
    Timeout.timeout(5) { storage.started.pop }
    storage.release << true
    Timeout.timeout(5) { storage.wait }
    saved = JSON.parse(File.binread(storage.path))
    assert(storage.error.nil? && saved['events'].first.dig('host', 'life_damage', '0') == 100,
      'Merging a later guest log lost earlier host evidence or tried to mutate a frozen record')
    assert(!guest.instance_variable_get(:@document)['events'].first.key?('host'),
      'Writer merge leaked prior host evidence into the recorder')
  ensure
    recorder.close
    guest&.close
    3.times { storage.release << true }
    Timeout.timeout(5) { storage.wait }
  end
end
puts 'PASS concurrent snapshot ownership, detached worker merge and retained host evidence'
