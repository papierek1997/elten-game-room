require 'digest'
require 'json'
require_relative '../../../lib/deathmatch/audio'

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
asset = GameRoomDeathmatch::AimAssist::SOUNDS.fetch(:target_lock)
assert(asset == 'deathmatch_target_lock', 'Lock changed its independently mapped sound identifier')
assert(GameRoomDeathmatch::Audio::ASSETS.include?(asset), 'Lock asset is not declared by Audio')
manifest = (defined?(BinaryRulesLoad) && BinaryRulesLoad.instance_variable_get(:@metadata)) || JSON.parse(read.call('manifest.json'))
app = JSON.parse(read.call('__app.rb').split('=begin Elten3AppInfo', 2).last.split('=end Elten3AppInfo', 2).first)
[manifest, app].each do |metadata|
  assert(metadata.fetch('required_assets').fetch('sounds').count(asset) == 1, 'Lock registration missing or duplicated')
end
bytes = read.call("Audio/#{asset}.opus")
hash = '0a3c9953b000c1f7cef5fdf9ff35430753bb50f2f64bf949a9cc24a22e76940b'
assert(Digest::SHA256.hexdigest(bytes) == hash, 'Lock differs from the measured two-click source adaptation')
assert(Digest::SHA256.hexdigest(read.call('Audio/deathmatch_radar.opus')) ==
  'd352ad853dbb47c31f684324f6e872ac8c52906545688da8eb77cdd2fdfbe233', 'Original ping was overwritten')
pages = []
offset = 0
while offset < bytes.bytesize
  assert(bytes.byteslice(offset, 4) == 'OggS', 'Lock is not a complete Ogg stream')
  segments = bytes.byteslice(offset + 27, bytes.getbyte(offset + 26)).bytes
  body = offset + 27 + segments.length
  pages << [bytes.byteslice(offset + 6, 8).unpack1('q<'), bytes.byteslice(body, segments.sum)]
  offset = body + segments.sum
end
head = pages.first[1]
assert(head.start_with?('OpusHead') && head.getbyte(9) == 1, 'Lock is not mono Opus')
assert(head.byteslice(12, 4).unpack1('V') == 48_000, 'Lock was not authored at 48 kHz')
samples = pages.last[0] - head.byteslice(10, 2).unpack1('v')
assert(samples == 3600, "Lock must retain the measured 75 ms two-click content, got #{samples} samples")
notice = read.call('LICENSES/RTR-DEATHMATCH.txt').force_encoding('UTF-8')
row = notice.lines.find { |line| line.split.first == asset }
assert(row && row.include?('Ping/ping.wav'), 'Lock provenance omits its original source')
assert(notice.include?(hash) && notice.include?('pitch') && notice.include?('45 ms'), 'Lock provenance omits the adaptation and encoded hash')
puts 'PASS v13 lock asset: separate mapping, manifests, 75ms mono 48kHz Opus, unchanged ping and derivative provenance'
