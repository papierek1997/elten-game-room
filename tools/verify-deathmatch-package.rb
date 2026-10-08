require 'json'
require 'digest'
require_relative '../test/support/binary_rules_load'

package, stage = ARGV
abort 'Usage: ruby tools/verify-deathmatch-package.rb PACKAGE.eltsetup STAGING' unless package && stage
records = BinaryRulesLoad.instance_variable_get(:@entries).dup
Zip::File.open(package) do |zip|
  setup = JSON.parse(zip.read('__manifest.json'))
  entry = setup.fetch('payload').fetch('entry')
  zip.each do |record|
    next if record.directory? || record.name == '__manifest.json' || record.name == entry
    key = record.name.tr('\\', '/').downcase
    raise "Duplicate package path: #{key}" if records.key?(key)
    records[key] = record.get_input_stream.read.b
  end
end
expected = Dir.glob(File.join(stage, '**/*')).select { |path| File.file?(path) }.to_h do |path|
  [path.delete_prefix(stage.tr('\\', '/').sub(%r{/$}, '') + '/').downcase, File.binread(path)]
end
raise "Package file set differs: missing=#{expected.keys - records.keys}; extra=#{records.keys - expected.keys}" unless expected.keys.sort == records.keys.sort
expected.each { |name, bytes| raise "Package changed bytes: #{name}" unless records.fetch(name) == bytes }
raise 'Development files leaked into package' if records.keys.any? { |name| name.start_with?('test/', 'tools/', 'docs/', '.git/') }
raise 'RTR notice absent from actual installer' unless records.key?('licenses/rtr-deathmatch.txt')
raise 'Wrong game count in installer' unless EltenGameRoom::GAME_REGISTRY.ids.length == 34
puts "PASS actual installer integrity: #{records.length} file names and byte contents match staging; no development files; RTR notice retained"
puts "SHA256 #{Digest::SHA256.file(package).hexdigest}"
