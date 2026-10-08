require 'json'
require_relative '../../../lib/deathmatch/audio'
require_relative '../../../tools/support/release_files'

root = File.expand_path('../../..', __dir__)
read = ->(relative) do
  path = File.join(root, relative)
  defined?(BinaryRulesLoad) ? BinaryRulesLoad.read(path) : File.binread(path)
end
assets = (1..10).map { |index| "rtr_rico_#{index}" }
raise 'Missing ricochet audio registry' unless (assets - GameRoomDeathmatch::Audio::ASSETS).empty?
manifest = (defined?(BinaryRulesLoad) && BinaryRulesLoad.instance_variable_get(:@metadata)) || JSON.parse(read.call('manifest.json'))
embedded = JSON.parse(read.call('__app.rb')[/=begin Elten3AppInfo\s*(.*?)=end Elten3AppInfo/m, 1])
files = GameRoomReleaseFiles.files(root) unless defined?(BinaryRulesLoad)
assets.each do |asset|
  [manifest, embedded].each do |metadata|
    raise "Missing/duplicate required sound #{asset}" unless metadata.fetch('required_assets').fetch('sounds').count(asset) == 1
  end
  path = "Audio/#{asset}.opus"
  raise "Release staging omits #{path}" if files && !files.include?(path)
  bytes = read.call(path)
  head = bytes.index('OpusHead')
  raise "Invalid Ogg Opus #{asset}" unless bytes.start_with?('OggS') && head && bytes.bytesize > 128
  raise "Changed original stereo channels #{asset}" unless bytes.getbyte(head + 9) == 2
  raise "Wrong sample rate #{asset}" unless bytes.byteslice(head + 12, 4).unpack1('V') == 48_000
end
puts 'PASS ten original ricochet filenames registered once in both manifests, included in staging, stereo 48 kHz Ogg Opus (package-aware)'
