require 'digest'
require 'json'
require_relative '../../../lib/deathmatch/audio'
require_relative '../../../tools/support/release_files'

def assert(value, message)
  raise message unless value
end

root = File.expand_path('../../..', __dir__)
read = ->(relative) do
  path = File.join(root, relative)
  if defined?(BinaryRulesLoad) && ARGV.first && relative.start_with?('LICENSES/')
    Zip::File.open(ARGV.first) { |zip| zip.read(relative) }
  else
    defined?(BinaryRulesLoad) ? BinaryRulesLoad.read(path) : File.binread(path)
  end
end
asset = GameRoomDeathmatch::Professions::SOUNDS.fetch(:arrow_flight)
assert(asset == 'deathmatch_arrow_flight', 'Flight is not separate from impact')
assert(GameRoomDeathmatch::Audio::ASSETS.include?(asset), 'Flight missing from audio asset declaration')
manifest = (defined?(BinaryRulesLoad) && BinaryRulesLoad.instance_variable_get(:@metadata)) || JSON.parse(read.call('manifest.json'))
app = JSON.parse(read.call('__app.rb').split('=begin Elten3AppInfo', 2).last.split('=end Elten3AppInfo', 2).first)
[manifest, app].each do |metadata|
  assert(metadata.fetch('required_assets').fetch('sounds').count(asset) == 1, 'Flight manifest entry missing or duplicated')
end
assert(GameRoomReleaseFiles.allowed?("Audio/#{asset}.opus"), 'Release staging excludes flight')
bytes = read.call("Audio/#{asset}.opus")
hash = 'd8958015dc602430668bc9533c4f6f049fd4dfab40262e9341f71b444a8394d5'
assert(Digest::SHA256.hexdigest(bytes) == hash, 'Flight differs from the measured impact-free adaptation')
{'deathmatch_arrow_flight_hit' => '255c9fd93374054e13510ff223f1f745e1f3bd615607b60f3bc7d97169c2ed7d',
 'deathmatch_arrow_wall' => '5a5471aad79b8b3071f27c698998e0684300a817a74eb9e4d14501548ef0dd74'}.each do |id, original|
  assert(Digest::SHA256.hexdigest(read.call("Audio/#{id}.opus")) == original, "Original #{id} changed")
end
pages = []
offset = 0
while offset < bytes.bytesize
  assert(bytes.byteslice(offset, 4) == 'OggS', 'Flight is not a complete Ogg stream')
  segments = bytes.byteslice(offset + 27, bytes.getbyte(offset + 26)).bytes
  body = offset + 27 + segments.length
  pages << [bytes.byteslice(offset + 6, 8).unpack1('q<'), bytes.byteslice(body, segments.sum)]
  offset = body + segments.sum
end
head = pages.first[1]
assert(head.start_with?('OpusHead') && head.getbyte(9) == 1, 'Flight must retain source mono channels')
assert(head.byteslice(12, 4).unpack1('V') == 48_000, 'Flight must retain 48 kHz')
assert(head.byteslice(16, 2).unpack1('s<') == -128, 'Flight lost its true-peak safety gain')
samples = pages.last[0] - head.byteslice(10, 2).unpack1('v')
assert(samples == 8160, 'Flight is not the measured 170 ms segment')
assert(GameRoomDeathmatch::ProjectileAudio::ARROW_FLIGHT_DURATION == samples / 48_000.0, 'Runtime flight duration differs from actual asset')
notice = read.call('LICENSES/DEATHMATCH_PROFESSIONS.txt').force_encoding('UTF-8')
assert(notice.include?(hash) && notice.include?('0.800–0.970 s') && notice.include?('creativecommons.org/licenses/by/4.0/'), 'Flight attribution or exact adaptation is missing')
puts 'PASS separate flight mapping, both manifests, staging, measured 170 ms mono Opus, original hashes and attribution'
