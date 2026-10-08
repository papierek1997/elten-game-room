require_relative '../support/assertions'
require_relative '../../lib/game_session_content'
include GameRoomTest::Assertions

content = GameRoomSessionContent
original = '{ "map": "rtr_arena" }'
assert(content.extract(original) == [original, nil], 'original wire options changed')
full = JSON.generate('map' => 'custom:fixture', content::OPTION_KEY => 'fixture payload')
wire, manifest = content.extract(full)
assert(!wire.include?('fixture payload'), 'stack options contain the payload')
assert(JSON.parse(content.hydrate(wire, manifest)) == JSON.parse(full), 'content was not restored')
assert(content.wire(full, manifest) == wire, 'same content cannot be republished')
assert(content.hydrate(wire, nil) == wire, 'missing content invented a replacement')
corrupt = manifest.merge('payload' => 'tampered')
assert(content.hydrate(wire, corrupt) == wire, 'unverified metadata content was accepted')
assert(content.hydrate(wire, manifest.merge('sha256' => '0' * 64)) == wire, 'mismatched content was accepted')

rejected = false
begin
  content.wire(full, corrupt)
rescue content::Error
  rejected = true
end
assert(rejected, 'a different map was uploaded into an immutable table')
[content::MAX_BYTES + 1, content::MAX_BYTES].each do |bytes|
  value = JSON.generate('map' => 'custom:fixture', content::OPTION_KEY => 'a' * bytes)
  begin
    packed, saved = content.extract(value)
    assert(bytes == content::MAX_BYTES && content.hydrate(packed, saved) == value, 'wrong payload boundary')
  rescue content::Error
    assert(bytes > content::MAX_BYTES, 'exact payload boundary rejected')
  end
end
puts 'PASS session content: byte-preserved originals, bounded immutable references, checked hydration'
