require_relative '../../support/deathmatch/custom_maps'
include GameRoomTest::Assertions

codec = GameRoomDeathmatch::CustomMaps
rows = GameRoomDeathmatch::MapData::RECORDS.map do |data|
  entry = codec.build(RTRMapImporter.rebuild(data))
  {id: data[:id], cells: data[:width] * data[:height], bytes: entry.compressed_bytes,
    fits_bytes: entry.compressed_bytes <= codec::MAX_COMPRESSED_BYTES, playable: entry.error.nil?, error: entry.error}
end
assert(rows.any? { |row| row[:playable] } && rows.any? { |row| !row[:playable] }, 'corpus does not test both outcomes')
puts JSON.pretty_generate(originals: rows.length, byte_limit: codec::MAX_COMPRESSED_BYTES,
  byte_fits: rows.count { |row| row[:fits_bytes] }, playable: rows.count { |row| row[:playable] }, maps: rows)

random = Random.new(725)
letters = Array.new(7000) { (97 + random.rand(26)).chr }.join
base = [1, ['Boundary', '2', '2', '0'], [['1', 9]], []]
exact = nil
(3500..6500).each do |size|
  value = base[0, 3] + [letters[0, size].scan(/.{1,128}/)]
  compressed = Zlib::Deflate.deflate(JSON.generate(value))
  if compressed.bytesize == codec::MAX_COMPRESSED_BYTES
    exact = value
    break
  end
end
assert(exact, 'no deterministic exact-boundary fixture was found')
assert(codec.load(CustomMapFixture.identity(exact), CustomMapFixture.payload(exact)).spawns.length == 8,
  'exact compressed-byte boundary was rejected')
puts 'PASS custom map original-corpus sanity report and exact compressed-byte boundary'
