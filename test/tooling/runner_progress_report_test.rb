require 'stringio'
require_relative '../run'
require_relative '../support/assertions'
require_relative '../support/temporary_directory'
include GameRoomTest::Assertions

GameRoomTest::TemporaryDirectory.create('runner-report-growth-') do |root|
  path, report = %w[observe.rb nested/result.json].map { |file| File.join(root, file) }
  FileUtils.mkdir_p(File.dirname(report))
  File.write(report, '[{"from":"an earlier run"}]')
  File.write(path, <<~'RUBY')
    require 'json'
    number, report = Integer(ARGV[0]), ARGV[1]
    unless number.zero?
      prior = JSON.parse(File.binread(report))
      abort 'Partial report did not match the completed scenarios' unless prior.map { |r| r.fetch('output') } ==
        Array.new(number) { |i| "#{i} Łukasz\n" }
    end
    puts "#{number} Łukasz"
  RUBY
  jobs = Array.new(8) { |i| {script: path, args: [i.to_s, report]} }
  count = 0
  original = JSON.method(:pretty_generate)
  JSON.define_singleton_method(:pretty_generate) do |value, *args, **kw|
    rows = value.is_a?(Array) ? value : [value]
    count += rows.count { |row| row.is_a?(Hash) && row.key?(:test) && row.key?(:outcome) }
    original.call(value, *args, **kw)
  end
  begin
    output = StringIO.new
    published = []
    output.define_singleton_method(:flush) { published << JSON.parse(File.binread(report)).length }
    results = GameRoomTestRunner.run(jobs, output: output, report: report)
  ensure
    JSON.define_singleton_method(:pretty_generate, original)
  end
  assert(GameRoomTestRunner.success?(results), results.inspect)
  assert_equal((1..jobs.size).to_a, published, 'A progress line was flushed before its valid JSON checkpoint')
  expected = JSON.parse(JSON.generate(results))
  assert_equal(expected, JSON.parse(File.binread(report)), 'Final report lost or duplicated a scenario')
  reference = File.join(root, 'reference.json')
  File.write(reference, JSON.pretty_generate(results) + "\n")
  assert_equal(File.binread(reference), File.binread(report), 'The runner changed the original per-platform report format')
  assert_equal(jobs.size, count, 'Progress rewrote previously formatted scenario results')
end
puts 'PASS runner incremental report: all intermediate JSON arrays, reused path, Unicode and exactly one serialization per result'
