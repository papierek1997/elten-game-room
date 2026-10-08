require_relative '../../support/deathmatch/custom_maps'
include GameRoomTest::Assertions

codec = GameRoomDeathmatch::CustomMaps
document = CustomMapFixture.document(name: 'Zażółć — custom')
entry = codec.build(document.serialize)
first = codec.load(entry.id, entry.payload)
second = codec.load(entry.id, entry.payload)
assert(entry.id.match?(/\Acustom:[a-f0-9]{32}\z/), 'custom ID is not content-based')
assert(CustomMapFixture.geometry(first) == CustomMapFixture.geometry(second), 'geometry differs between clients')
assert(!first.equal?(second), 'clients share a mutable map instance')
assert(first.name == document.name && first.spawns.length == 8, 'header or spawns lost')
assert(first.doors.length == 1 && first.tile_at(12, 10) == '2', 'door/material lost')
assert(entry.compressed_bytes <= codec::MAX_COMPRESSED_BYTES, 'local map exceeds the codec budget')
assert(codec.build(document.serialize).id == entry.id, 'identity is not deterministic')

reject = lambda do |id, encoded|
  rejected = false
  begin
    codec.load(id, encoded)
  rescue codec::Error
    rejected = true
  end
  assert(rejected, 'hostile map was accepted')
end
reject.call('custom:' + '0' * 32, entry.payload)
reject.call(entry.id, '!not-base64!')
reject.call(entry.id, Base64.strict_encode64('x' * (codec::MAX_COMPRESSED_BYTES + 1)))
reject.call(entry.id, Base64.strict_encode64(Zlib::Deflate.deflate('x' * (codec::MAX_INFLATED_BYTES + 1))))
reject.call(entry.id, Base64.strict_encode64(Base64.strict_decode64(entry.payload) + 'extra'))
[
  [2, ['Map', '2', '2', '0'], [['1', 9]], []],
  [1, ['Map', '1000', '1000', '0'], [['1', 1_002_001]], []],
  [1, ['Map', '2', '2', '0'], [['1', 10**40]], []],
  [1, ['Map', '2', '2', '0'], [['1', -9]], []],
  [1, ['Map', '2', '2', '0'], [['1', 8]], []],
  [1, ['Map', '2', '2', '129'], [['1', 9]], []],
  [1, ['Map', '2', '2', '0'], [['0', 9]], []],
  [1, ['Map', '2', '2', '0'], [['1', 9]], [nil]],
  [1, ['Map', '2', '2', '0'], [['1', 9]], ['x' * (codec::MAX_LINE_BYTES + 1)]]
].each { |value| reject.call(CustomMapFixture.identity(value), CustomMapFixture.payload(value)) }

original = GameRoomDeathmatch::Maps.fetch('rtr_arena')
assert(codec.resolve({'map' => 'rtr_arena'}).equal?(original), 'original catalogue changed')
puts 'PASS custom map codec: independent geometry, exact identity, bounded inflate/runs, explicit rejection, original identity'
