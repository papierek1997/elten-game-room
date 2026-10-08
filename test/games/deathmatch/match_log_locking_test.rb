require 'tmpdir'
require 'timeout'
require_relative '../../support/deathmatch_match_log'
include DeathmatchMatchLogTest

class PausedMatchLogStorage < GameRoomDeathmatch::MatchLogStorage
  def initialize(program, entered, release)
    super(program)
    @entered, @release = entered, release
  end

  def atomic_write(path, text)
    if path.end_with?('.json')
      @entered << :locked
      @release.pop
    end
    super
  end
end

class ObservedMatchLogStorage < GameRoomDeathmatch::MatchLogStorage
  def initialize(program, started, writes)
    super(program)
    @started, @writes = started, writes
  end

  def write(document)
    @started << :attempt
    super
  end

  def atomic_write(path, text)
    @writes << path
    super
  end
end

root = File.expand_path('../../../tmp', __dir__)
FileUtils.mkdir_p(root)
Dir.mktmpdir('match-log-locking-', root) do |directory|
  document = JSON.parse(File.binread(File.expand_path('../../fixtures/deathmatch/mid_match_log.json', __dir__)))
  newer = Marshal.load(Marshal.dump(document))
  document['header']['saved_at'] = '2026-10-04T15:42:08Z'
  document['host_observations'] = {'old' => {'dealt' => [1], 'taken' => [2]}}
  newer['header']['saved_at'] = '2026-10-04T15:43:08Z'
  newer['host_observations'] = {'new' => {'dealt' => [3], 'taken' => [4]}}
  entered, release, started, writes = Queue.new, Queue.new, Queue.new, Queue.new
  program = Struct.new(:data_path).new(directory)
  first = PausedMatchLogStorage.new(program, entered, release)
  second = ObservedMatchLogStorage.new(program, started, writes)
  begin
    first.submit(document)
    Timeout.timeout(5) { entered.pop }
    account = File.dirname(first.path)
    lock = File.join(account, '.locks', "#{document.dig('header', 'match_id')}.lock")
    assert(File.file?(lock), 'The shared lock is not in the internal .locks directory')
    second.submit(newer)
    Timeout.timeout(5) { started.pop }
    begin
      Timeout.timeout(0.1) { writes.pop }
      raise 'A second writer entered while the first still held the match lock'
    rescue Timeout::Error
      puts 'PASS concurrent writers use the same persistent internal lock'
    end
  ensure
    release << true
    Timeout.timeout(5) { first.wait; second.wait }
  end
  assert(first.error.nil? && second.error.nil?, "Concurrent write failed: #{first.error}, #{second.error}")
  assert(first.path == second.path, 'Concurrent writers chose different match files')
  saved = JSON.parse(File.binread(second.path))
  assert(saved['host_observations'].keys.sort == %w[new old], 'Serializing concurrent writes lost an observation period')
  assert(saved.dig('header', 'saved_at') == newer.dig('header', 'saved_at'), 'An older write replaced the latest snapshot')
  report_path = second.path.sub(/\.json\z/, '.txt')
  assert(File.binread(report_path) == GameRoomDeathmatch::MatchLogReport.new(saved).text.b, 'JSON and TXT describe different snapshots')
  expected = [File.basename(second.path), File.basename(report_path)].sort
  files = -> { Dir.children(account).select { |name| File.file?(File.join(account, name)) }.sort }
  assert(files.call == expected && File.file?(lock), 'User report folder is cluttered or the persistent lock was removed')
  failing = GameRoomDeathmatch::MatchLogStorage.new(program)
  failing.define_singleton_method(:atomic_write) do |path, text|
    if path.end_with?('.txt') && !@failed_once
      @failed_once = true
      raise IOError, 'simulated report write error'
    end
    super(path, text)
  end
  failing.submit(newer)
  Timeout.timeout(5) { failing.wait }
  assert(failing.error == 'IOError', 'Write failure was not reported')
  assert(files.call == expected && File.file?(lock), 'Failed write leaked a visible lock or removed the shared lock')
  failing.submit(newer)
  Timeout.timeout(5) { failing.wait }
  assert(failing.error.nil? && files.call == expected, 'A failed writer left the match lock held')
  assert(File.binread(report_path) == GameRoomDeathmatch::MatchLogReport.new(JSON.parse(File.binread(second.path))).text.b,
    'Recovery did not restore the JSON/TXT pair')
  assert(Dir.glob(File.join(account, '**', '*.tmp-*')).empty?, 'Temporary output files leaked')
  puts 'PASS serialized JSON/TXT pairs, merged observations, hidden stable locks and recovery after a failed write'
end
