require 'digest'
require 'json'
require_relative '../../../lib/deathmatch/audio'

def assert(condition, message)
  raise message unless condition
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
asset = GameRoomDeathmatch::Audio::RADAR_ASSET
assert(asset == 'deathmatch_radar', 'Radar asset name changed without its provenance')
assert(GameRoomDeathmatch::Audio::ASSETS.include?(asset), 'Radar is not declared by its audio class')


PING_SOURCE_SHA256 = 'b146a963c8d082b586d6edee53f0cadb24300ae9435bd479084ccb7df0c52742'.freeze
PING_OPUS_SHA256 = 'd352ad853dbb47c31f684324f6e872ac8c52906545688da8eb77cdd2fdfbe233'.freeze
WALL_SCANNER_FREE_OPUS_SHA256 = 'a1819144854feeb0b33558140361f26c1de1d2b687319e0b9f91410224d8ca2f'.freeze

bytes = read.call("Audio/#{asset}.opus")
digest = Digest::SHA256.hexdigest(bytes)
assert(digest != WALL_SCANNER_FREE_OPUS_SHA256, 'Radar still uses the wall-scanner Radar/Free.wav recording')
assert(digest == PING_OPUS_SHA256, "Radar is not the verified Ping/ping.wav encoding: #{digest}")

pages = []
offset = 0
while offset < bytes.bytesize
  assert(bytes.byteslice(offset, 4) == 'OggS', 'Radar is not a well-formed Ogg stream')
  segments = bytes.byteslice(offset + 27, bytes.getbyte(offset + 26)).bytes
  body = offset + 27 + segments.length
  pages << [bytes.byteslice(offset + 6, 8).unpack1('q<'), bytes.byteslice(body, segments.sum)]
  offset = body + segments.sum
end
head = pages.first[1]
assert(head.start_with?('OpusHead'), 'Radar is not an Ogg Opus stream')
assert(head.getbyte(9) == 1, 'Radar is not positional mono')
assert(head.byteslice(12, 4).unpack1('V') == 48_000, 'Radar was not authored at 48 kHz')
content = pages.last[0] - head.byteslice(10, 2).unpack1('v')
assert(content == 2_880, "Radar is not the complete 60 ms original ping (#{content} samples)")

notice = read.call('LICENSES/RTR-DEATHMATCH.txt').force_encoding('UTF-8')
row = notice.lines.find { |line| line.split.first == asset }
assert(row && row.split[1] == 'Ping/ping.wav', 'Provenance table does not map the radar to Ping/ping.wav')
[PING_SOURCE_SHA256, PING_OPUS_SHA256].each do |hash|
  assert(notice.include?(hash), "Provenance notice omits radar hash #{hash}")
end
puts 'PASS Deathmatch radar asset: original Ping/ping.wav, 60 ms mono 48 kHz Opus, provenance hashes'

manifest = (defined?(BinaryRulesLoad) && BinaryRulesLoad.instance_variable_get(:@metadata)) || JSON.parse(read.call('manifest.json'))
app = read.call('__app.rb')
embedded = JSON.parse(app.split('=begin Elten3AppInfo', 2).last.split('=end Elten3AppInfo', 2).first)
{
  'deathmatch_radar_friend' => '1a79ad98f9a3bc6fd261a2d872098c1d5115100f7ad172380076ed002429f0bf',
  'deathmatch_locate' => '2d4e29dbc599736ac22f31d724dfe8db31926abfb71ebf40ab10b8597a1dde6f'
}.each do |name, expected|
  assert(GameRoomDeathmatch::Audio::ASSETS.include?(name), "Team radar asset is not declared: #{name}")
  [manifest, embedded].each do |metadata|
    assert(metadata.fetch('required_assets').fetch('sounds').count(name) == 1, "Missing or duplicated team radar registration: #{name}")
  end
  actual = Digest::SHA256.hexdigest(read.call("Audio/#{name}.opus"))
  assert(actual == expected, "Team radar asset differs from the approved recording: #{name} (#{actual})")
end
puts 'PASS Deathmatch team radar assets: prepared v6 friend ping, unchanged enemy ping, both manifests registered'

{
  neutral: ['deathmatch_radar_back', '1615eff9b99ff903e7f18cdef96bfe92e3ce2f2c3eed7d297518a436af2321ed', 2880, -209],
  enemy: ['deathmatch_locate_back', '06e7d27998ea1d12c5dd536246addf61331299b13f3c1a37a44a179e948deb0a', 7272, 0],
  friend: ['deathmatch_radar_friend_back', 'c1f56df7aa48c319629fe2093aab33b059b6ff35f4cfe327f03e25e6d2ae9ba9', 2510, -420]
}.each do |kind, (name, expected, samples, gain)|
  assert(GameRoomDeathmatch::Audio::RADAR_BACK_ASSETS[kind] == name, "Wrong rear asset mapping for #{kind}")
  assert(GameRoomDeathmatch::Audio::ASSETS.count(name) == 1, "Missing or duplicated runtime rear asset: #{name}")
  [manifest, embedded].each do |metadata|
    assert(metadata.fetch('required_assets').fetch('sounds').count(name) == 1, "Missing or duplicated rear radar registration: #{name}")
  end
  bytes = read.call("Audio/#{name}.opus")
  assert(Digest::SHA256.hexdigest(bytes) == expected, "Rear radar differs from measured low-pass recording: #{name}")
  offset, pages = 0, []
  while offset < bytes.bytesize
    assert(bytes.byteslice(offset, 4) == 'OggS', "Invalid Ogg page: #{name}")
    segments = bytes.byteslice(offset + 27, bytes.getbyte(offset + 26)).bytes
    body = offset + 27 + segments.length
    pages << [bytes.byteslice(offset + 6, 8).unpack1('q<'), bytes.byteslice(body, segments.sum)]
    offset = body + segments.sum
  end
  header = pages.first.last
  assert(header.start_with?('OpusHead') && header.getbyte(9) == 1, "Rear radar is not mono Opus: #{name}")
  assert(header.byteslice(12, 4).unpack1('V') == 48_000, "Rear radar rate changed: #{name}")
  assert(header.byteslice(16, 2).unpack1('s<') == gain, "Rear radar peak-limit gain changed: #{name}")
  assert(pages.last.first - header.byteslice(10, 2).unpack1('v') == samples, "Rear radar duration changed: #{name}")
  assert(notice.include?("#{name} |") && notice.include?(expected), "Missing rear provenance: #{name}")
end
assert(notice.include?('lowpass=f=1800,lowpass=f=1800,volume=2.0'), 'Rear filter recipe is absent from attribution')
puts 'PASS measured rear radar variants: exact low-pass bytes, mono 48 kHz Opus, unchanged durations, peak-limit gain and both manifests'
