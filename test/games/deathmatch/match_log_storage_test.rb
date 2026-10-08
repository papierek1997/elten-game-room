require 'tmpdir'
require 'timeout'
require_relative '../../support/deathmatch_match_log'
require_relative '../../support/localization'
include DeathmatchMatchLogTest
T = DeathmatchMatchLogTest
FileUtils.mkdir_p(File.expand_path('../../../tmp', __dir__))
GameRoomTestLocalization.use_language('pl')
Dir.mktmpdir('match-log-storage-', File.expand_path('../../../tmp', __dir__)) do |root|
  gate, entered = Queue.new, Queue.new
  program = Object.new
  program.define_singleton_method(:data_path) { entered << Thread.current; gate.pop; root }
  storage = GameRoomDeathmatch::MatchLogStorage.new(program)
  memory = T::Storage.new
  recorder = T.recorder(memory, clock: -> { 900.0 })
  recorder.observe(T.replay([T.event('dm_kill', '1:0:1', 1)]), owner: 'Alice', host: false)
  recorder.close
  document = memory.last
  begin
    storage.submit(Marshal.load(Marshal.dump(document)))
    thread = Timeout.timeout(5) { entered.pop }
    assert(thread != Thread.current && storage.path.nil?, 'Storage resolved data_path or blocked on the UI thread')
    gate << true
    storage.wait
    assert(storage.error.nil?, "Storage failed: #{storage.error}")
    assert(File.basename(storage.path).match?(/\A\d{8}-\d{6}-a{24}\.json\z/), 'Unexpected file name')
    bytes = File.binread(storage.path)
    assert(!bytes.include?("\n") && JSON.parse(bytes)['events'].length == 1, 'Storage is not compact valid JSON')
    report = File.read(storage.path.sub(/\.json\z/, '.txt'), encoding: 'UTF-8')
    assert(report.valid_encoding? && report.include?('Dziennik meczu') && report.include?('UWAGA:'), 'Polish report is missing or not UTF-8')
    assert(report.include?('Miejsce 1, Alice') && report.include?('Miejsce 2, Bob') && !report.include?('Miejsce 0'), 'Polish report must number seats from one')
    assert(JSON.parse(bytes)['roster'].map { |row| row['seat'] } == [0, 1], 'JSON seats must remain zero-based')
    assert(!report.include?('PROBLEM:') && report.lines.all? { |line| line.start_with?('OK:', 'UWAGA:') }, 'Clean report is misleading or has unlabelled lines')
    storage.submit(Marshal.load(Marshal.dump(document)))
    storage.wait
    assert(storage.error.nil? && Dir.glob(File.join(root, '**', '*.json')).length == 1, 'Second flush created a second match file')
    newer = Marshal.load(Marshal.dump(document))
    newer['header']['saved_at'] = '2099-01-01T00:00:00.000000Z'
    newer['final']['marker'] = 'newer replay'
    storage.submit(newer)
    storage.wait
    storage.submit(Marshal.load(Marshal.dump(document)))
    storage.wait
    assert(JSON.parse(File.binread(storage.path))['final']['marker'] == 'newer replay', 'Delayed old close overwrote a newer recording')
    other = GameRoomDeathmatch::MatchLogStorage.new(Struct.new(:data_path).new(root))
    second = Marshal.load(Marshal.dump(document))
    second['header']['viewer'] = 'Bob'
    other.submit(second)
    other.wait
    assert(other.path != storage.path && Dir.glob(File.join(root, '**', '*.json')).length == 2, 'Local accounts overwrite each other')
    rematch = GameRoomDeathmatch::MatchLogStorage.new(Struct.new(:data_path).new(root))
    fresh = Marshal.load(Marshal.dump(document))
    fresh['header']['match_id'] = 'b' * 24
    rematch.submit(fresh)
    rematch.wait
    assert(rematch.error.nil? && rematch.path != storage.path && File.file?(storage.path), 'Rematch overwrote or removed the old match')
    assert(Dir.glob(File.join(root, '**', '*.tmp-*')).empty?, 'Atomic replacement leaked temporary files')
    example = File.expand_path('../../../tmp/match-log-example.txt', __dir__)
    File.write(example, report, encoding: 'UTF-8')
    puts "PASS asynchronous atomic local JSON/TXT, Polish report, stable file identity and account isolation; example #{example}"
  ensure
    gate << true
    storage.wait
  end
end
broken = GameRoomDeathmatch::MatchLogStorage.new(Object.new)
memory = T::Storage.new
recorder = T.recorder(memory)
recorder.observe(T.replay, owner: 'Alice', host: false)
recorder.close
broken.submit(memory.last)
broken.wait
assert(broken.error == 'NoMethodError', 'Storage failure was not isolated and exposed')
puts 'PASS storage failure does not escape to gameplay'
