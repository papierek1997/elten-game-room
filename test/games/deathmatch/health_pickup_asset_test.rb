require 'digest'
require 'json'
require_relative '../../../lib/deathmatch/audio'

def assert(condition, message)
  raise message unless condition
end

def section(text, title)
  lines = text.lines.map { |line| line.chomp.chomp("\r") }
  start = lines.index(title)
  return '' unless start
  heading = ->(index) do
    !lines[index].match?(/\A-{3,}\z/) &&
      (lines[index].start_with?('#') || (!lines[index].empty? && lines[index + 1].to_s.match?(/\A-{3,}\z/)))
  end
  finish = ((start + 1)...lines.length).find { |index| heading.call(index) } || lines.length
  lines[start...finish].join("\n")
end

root = File.expand_path('../../..', __dir__)
read = ->(relative) do
  path = File.join(root, relative)
  if defined?(BinaryRulesLoad) && ARGV.first && (relative.start_with?('LICENSES/') || relative == 'THIRD_PARTY_NOTICES.md')
    Zip::File.open(ARGV.first) { |zip| zip.read(relative) }
  else
    defined?(BinaryRulesLoad) ? BinaryRulesLoad.read(path) : File.binread(path)
  end
end

ASSET = 'rtr_present_health_take'.freeze
RTR_GET_HEALTH_OPUS_SHA256 = '9535b7fe076f7254de854660e4968e917d9e996b41e769dedaba764ac47b4db5'.freeze
POTION_PREVIEW_SHA256 = '3140a67a28489cfb07bd91ebb04dfbe2a6e38459f9c2187387f0f47a244cf8ad'.freeze
POTION_OPUS_SHA256 = '2a816dc54e2dd1390aa4dc94ba91ed120a2a8dbb3527650b08d609d23dfc98fd'.freeze
FREESOUND = 'https://freesound.org/s/41529/'.freeze
CC_BY = 'https://creativecommons.org/licenses/by/4.0/'.freeze

assert(GameRoomDeathmatch::Audio::ASSETS.include?(ASSET), 'Health pickup is not declared by the Deathmatch audio class')
bytes = read.call("Audio/#{ASSET}.opus")
digest = Digest::SHA256.hexdigest(bytes)
assert(digest != RTR_GET_HEALTH_OPUS_SHA256, 'Health pickup still plays the RTR Objects/GET_Health.wav recording')
assert(digest == POTION_OPUS_SHA256, "Health pickup is not the prepared PotionDrinkLONG encoding: #{digest}")

pages = []
offset = 0
while offset < bytes.bytesize
  assert(bytes.bytesize >= offset + 27 && bytes.byteslice(offset, 4) == 'OggS', 'Health pickup is not a well-formed Ogg stream')
  segments = bytes.byteslice(offset + 27, bytes.getbyte(offset + 26)).to_s.bytes
  body = offset + 27 + segments.length
  assert(segments.length == bytes.getbyte(offset + 26) && bytes.bytesize >= body + segments.sum, 'Health pickup Ogg page is truncated')
  pages << [bytes.byteslice(offset + 6, 8).unpack1('q<'), bytes.byteslice(body, segments.sum)]
  offset = body + segments.sum
end
head = pages.first[1]
assert(head.start_with?('OpusHead'), 'Health pickup is not an Ogg Opus stream')
assert(head.getbyte(9) == 1, 'Health pickup is not positional mono')
assert(head.byteslice(12, 4).unpack1('V') == 48_000, 'Health pickup was not authored at 48 kHz')
content = pages.last[0] - head.byteslice(10, 2).unpack1('v')
assert(content == 25_241, "Health pickup is not the complete 0.526 s potion recording (#{content} samples)")

manifest = (defined?(BinaryRulesLoad) && BinaryRulesLoad.instance_variable_get(:@metadata)) || JSON.parse(read.call('manifest.json'))
app = read.call('__app.rb')
embedded = JSON.parse(app.split('=begin Elten3AppInfo', 2).last.split('=end Elten3AppInfo', 2).first)
[manifest, embedded].each do |metadata|
  assert(metadata.fetch('required_assets').fetch('sounds').count(ASSET) == 1, 'Missing or duplicated health pickup registration')
end
puts 'PASS Deathmatch health pickup asset: prepared PotionDrinkLONG Opus, 48 kHz mono, both manifests registered'

notices = read.call('THIRD_PARTY_NOTICES.md').force_encoding('UTF-8')
credit = section(notices, '### Deathmatch — dźwięk podniesienia zdrowia')
['`Audio/rtr_present_health_take.opus`', 'PotionDrinkLONG.wav', 'Jamius', FREESOUND, 'CC BY 4.0', CC_BY,
  'preview-hq-ogg', '144 kb/s VBR', '48 kHz', POTION_OPUS_SHA256].each do |fact|
  assert(credit.include?(fact), "Third-party notice omits health pickup attribution fact: #{fact}")
end

notice = read.call('LICENSES/RTR-DEATHMATCH.txt').force_encoding('UTF-8')
rows = notice.lines.select { |line| line.split('|').first.to_s.strip == ASSET }
assert(rows.length <= 1, 'RTR provenance table lists the health pickup more than once')
assert(rows.all? { |row| row.include?('replaced in RTR v6') }, 'RTR provenance table still presents GET_Health.wav as the current health pickup')
v6 = section(notice, 'RTR v6 health pickup')
[ASSET, 'PotionDrinkLONG.wav', 'Jamius', FREESOUND, 'CC BY 4.0', CC_BY, POTION_PREVIEW_SHA256, POTION_OPUS_SHA256,
  'not covered by the RTR permission', 'Changes: converted once to mono Ogg Opus', '144 kb/s VBR', '48 kHz',
  'No trimming, gain,'].each do |fact|
  assert(v6.include?(fact), "RTR provenance notice omits health pickup fact: #{fact}")
end
puts 'PASS Deathmatch health pickup provenance: Jamius, CC BY 4.0, source link, conversion and hashes'
