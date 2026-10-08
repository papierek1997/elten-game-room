require 'tmpdir'
require 'timeout'
require_relative '../../support/deathmatch_match_log'
require_relative '../../../lib/deathmatch/match_log_client'
include DeathmatchMatchLogTest
T = DeathmatchMatchLogTest

class PeriodicLogStorage < GameRoomDeathmatch::MatchLogStorage
  attr_reader :waits, :writes

  def initialize(program, clock:)
    @waits, @writes = Queue.new, Queue.new
    super
  end

  def wake
    @mutex.synchronize { @condition.broadcast }
  end

  private

  def wait_for_flush(seconds)
    @waits << [seconds, Thread.current]
    @condition.wait(@mutex)
  end

  def write(document)
    super
    @writes << [document, Thread.current]
  end
end

def take(queue)
  Timeout.timeout(5) { queue.pop }
end

def idle(storage)
  Timeout.timeout(5) { storage.wait }
end

FileUtils.mkdir_p(File.expand_path('../../../tmp', __dir__))
Dir.mktmpdir('match-log-periodic-', File.expand_path('../../../tmp', __dir__)) do |root|
  now = 0.0
  data_threads = []
  program = Object.new
  program.define_singleton_method(:data_path) { data_threads << Thread.current; root }
  storage = PeriodicLogStorage.new(program, clock: -> { now })
  recorder = T.recorder(storage, clock: -> { now })
  observe = ->(events) { recorder.observe(T.replay(events), owner: 'Alice', host: false) }
  events = []
  begin
    observe.call(events)
    assert(storage.instance_variable_get(:@worker).nil?, 'An empty log must not create a timer or writer')
    now = 10.0
    events << T.event('dm_kill', '1:0:1', 1)
    observe.call(events)
    seconds, thread = take(storage.waits)
    assert(seconds == 50.0 && thread != Thread.current, 'Periodic flush must wait for the 60-second wall-clock deadline in the writer')
    queued_at = storage.instance_variable_get(:@pending).dig('header', 'saved_at')
    now = 59.0
    storage.wake
    assert(take(storage.waits).first == 1.0 && storage.writes.empty?, 'A dirty log wrote before 60 seconds')
    assert(data_threads.empty? && Dir.children(root).empty?, 'Waiting for the deadline accessed the data directory')
    now = 60.0
    storage.wake
    idle(storage)
    document, thread = take(storage.writes)
    assert(thread != Thread.current && data_threads == [thread], 'Periodic disk access ran on the game thread')
    assert(document['events'].length == 1 && document['header']['flush_reason'] == 'periodic', 'The quiet frag match was not flushed at 60 seconds')
    assert(document.dig('header', 'duration_seconds') == 60.0 && !document['header']['ended_at'], 'Periodic flush ended or misdated the ongoing match')
    assert(document.dig('header', 'saved_at') == queued_at, 'Waiting must not make an older snapshot appear newer than a later close')
    assert(storage.writes.empty?, 'One deadline wrote more than once')
    now = 120.0
    storage.wake
    observe.call(events)
    idle(storage)
    assert(storage.writes.empty? && storage.instance_variable_get(:@worker).nil?, 'An unchanged log wrote or kept an idle polling worker')
    events << T.event('dm_kill', '2:1:0', 2)
    observe.call(events)
    idle(storage)
    assert(take(storage.writes).first['events'].length == 2, 'New events after the idle interval did not flush')
    now = 121.0
    events << T.event('dm_kill', '3:0:1', 3)
    observe.call(events)
    assert(take(storage.waits).first == 59.0, 'The next periodic flush was not measured from the previous write')
    now = 130.0
    events << T.event('dm_kill', '4:1:0', 4)
    observe.call(events)
    assert(take(storage.waits).first == 50.0, 'New events postponed or bypassed the existing deadline')
    now = 180.0
    storage.wake
    idle(storage)
    assert(take(storage.writes).first['events'].length == 4 && storage.writes.empty?, 'The deadline did not coalesce newer events into exactly one snapshot')
    now = 181.0
    events << T.event('dm_kill', '5:0:1', 5)
    observe.call(events)
    assert(take(storage.waits).first == 59.0, 'A new interval bypassed the 60-second limit')
    recorder.close('disabled')
    idle(storage)
    disabled = take(storage.writes).first
    assert(disabled['events'].length == 5 && disabled['header']['flush_reason'] == 'disabled', 'Disable failed to flush the newest pending events immediately')
    saved = File.binread(storage.path)
    now = 300.0
    storage.wake
    observe.call(events + [T.event('dm_kill', '6:0:1', 6)])
    idle(storage)
    assert(storage.writes.empty? && File.binread(storage.path) == saved, 'Disabled logging retained a timer or wrote again')
  ensure
    recorder.close
    idle(storage)
  end
  off = Object.new.extend(GameRoomDeathmatch::MatchLogClient)
  program.define_singleton_method(:deathmatch_preferences) { {'match_log' => false} }
  off.instance_variable_set(:@program, program)
  off.instance_variable_set(:@clock, -> { now })
  off.instance_variable_set(:@replay, T.replay(events))
  before_calls = data_threads.dup
  before_files = Dir.glob(File.join(root, '**', '*')).to_h { |path| [path, File.mtime(path)] }
  off.send(:refresh_match_log_setting)
  now += 120.0
  off.send(:synchronize_match_log, T.replay(events))
  assert(off.instance_variable_get(:@match_log).nil?, 'OFF allocated a periodic recorder or writer')
  assert(data_threads == before_calls && before_files.all? { |path, time| File.mtime(path) == time }, 'OFF accessed or changed the saved logs')
end
puts 'PASS fake wall clock, 60-second asynchronous dirty-only flush, no idle polling, coalescing and OFF cancellation'

%w[round_end finished closed].each do |reason|
  Dir.mktmpdir('match-log-boundary-', File.expand_path('../../../tmp', __dir__)) do |root|
    now = 0.0
    storage = PeriodicLogStorage.new(Struct.new(:data_path).new(root), clock: -> { now })
    recorder = T.recorder(storage, clock: -> { now })
    begin
      events = [T.event('dm_kill', '1:0:1', 1)]
      recorder.observe(T.replay(events), owner: 'Alice', host: false)
      assert(take(storage.waits).first == 60.0, 'Initial pending snapshot skipped the deadline')
      now = 10.0
      reason == 'closed' ? recorder.close : recorder.flush(reason)
      idle(storage)
      assert(take(storage.writes).first['header']['flush_reason'] == reason, 'A boundary did not wake the waiting writer immediately')
      if reason == 'round_end'
        now = 11.0
        events << T.event('dm_kill', '2:1:0', 2)
        recorder.observe(T.replay(events), owner: 'Alice', host: false)
        assert(take(storage.waits).first == 59.0, 'Boundary flush did not reset the periodic deadline')
        storage.cancel
        idle(storage)
      end
      now = 120.0
      storage.wake
      idle(storage)
      assert(storage.writes.empty?, 'A boundary or cancel left a stale periodic snapshot')
    ensure
      recorder.close
      idle(storage)
    end
  end
end
puts 'PASS immediate round/end/close flush, reset deadline and pending cancellation'

Dir.mktmpdir('match-log-timer-', File.expand_path('../../../tmp', __dir__)) do |root|
  clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
  storage = GameRoomDeathmatch::MatchLogStorage.new(Struct.new(:data_path).new(root), clock: clock)
  recorder = T.recorder(storage, clock: clock)
  begin
    deadline = clock.call + 0.05
    storage.instance_variable_set(:@next_flush_at, deadline)
    recorder.observe(T.replay([T.event('dm_kill', '1:0:1', 1)]), owner: 'Alice', host: false)
    idle(storage)
    assert(clock.call >= deadline && storage.error.nil? && storage.path, 'Real condition-variable timeout did not write without frame callbacks')
    assert(JSON.parse(File.binread(storage.path)).dig('header', 'flush_reason') == 'periodic', 'Real timer failed to flush the ongoing match')
  ensure
    recorder.close
    idle(storage)
  end
end
puts 'PASS production condition-variable timeout without game frames'
