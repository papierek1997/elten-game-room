require 'digest'
require_relative '../../../lib/deathmatch/maps'
require_relative '../../../tools/import-rtr-maps'
require_relative '../../../lib/deathmatch/map_editor/document'

originals = GameRoomDeathmatch::Maps.all.select { |map| map.data && map.data[:source_sha256] && !map.data[:generation] }
raise 'Expected exactly 41 original maps' unless originals.length == 41
originals.each do |map|
  raw = RTRMapImporter.rebuild(map.data)
  if ENV['RTR_ORIGINAL_MAPS']
    disk = File.binread(File.join(ENV.fetch('RTR_ORIGINAL_MAPS'), map.data.fetch(:source_file)))
    raise "Catalog differs from original #{map.id}" unless raw == disk
    raw = disk
  end
  document = GameRoomDeathmatch::MapEditor::Document.parse(raw, source_file: map.data[:source_file])
  restored = document.serialize
  raise "Round-trip bytes differ: #{map.id}" unless restored == raw
  raise "Round-trip SHA-256 differs: #{map.id}" unless Digest::SHA256.hexdigest(restored) == map.data[:source_sha256]
  puts "PASS byte-identical Document round-trip #{map.data[:source_file]} #{Digest::SHA256.hexdigest(restored)}"
end
puts 'PASS all 41 original RTR maps retain their exact bytes and SHA-256'
