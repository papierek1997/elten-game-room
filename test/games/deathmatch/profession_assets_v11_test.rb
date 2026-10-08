require 'json'
require_relative '../../../lib/deathmatch/audio'
require_relative '../../../tools/support/release_files'

root = File.expand_path('../../..', __dir__)
read = ->(path) { defined?(BinaryRulesLoad) ? BinaryRulesLoad.read(File.join(root, path)) : File.binread(File.join(root, path)) }
metadata = defined?(BinaryRulesLoad) && BinaryRulesLoad.instance_variable_get(:@metadata)
metadata ||= JSON.parse(read.call('manifest.json'))
embedded = JSON.parse(read.call('__app.rb')[/=begin Elten3AppInfo\s*(.*?)=end Elten3AppInfo/m, 1])
assets = GameRoomDeathmatch::Professions::SOUNDS.values.uniq - ['deathmatch_radar']
raise 'Expected eighteen real profession assets' unless assets.length == 18
files = GameRoomReleaseFiles.files(root) unless defined?(BinaryRulesLoad)
credits = read.call('LICENSES/DEATHMATCH_PROFESSIONS.txt')
raise 'Non-commercial restrictions missing' unless credits.include?('NON-COMMERCIAL ONLY') && credits.include?('by-nc/4.0/')
assets.each do |asset|
  raise "Audio registry missing #{asset}" unless GameRoomDeathmatch::Audio::ASSETS.include?(asset)
  [metadata, embedded].each do |data|
    raise "Manifest missing/duplicate #{asset}" unless data.fetch('required_assets').fetch('sounds').count(asset) == 1
  end
  path = "Audio/#{asset}.opus"
  raise "Uncredited #{asset}" unless credits.include?(path)
  raise "Staging omits #{asset}" if files && !files.include?(path)
  bytes = read.call(path)
  offset = bytes.index('OpusHead')
  raise "Invalid Opus #{asset}" unless bytes.start_with?('OggS') && offset && bytes.bytesize > 128
  raise "Invalid channels #{asset}" unless [1, 2].include?(bytes.getbyte(offset + 9))
  raise "Invalid rate #{asset}" unless bytes.byteslice(offset + 12, 4).unpack1('V') == 48_000
end
raise 'Staging omits credit document' if files && !files.include?('LICENSES/DEATHMATCH_PROFESSIONS.txt')
raise 'Source manifest lost LF' if !defined?(BinaryRulesLoad) && read.call('__app.rb').include?("\r\n")
puts 'PASS eighteen registered/credited Ogg Opus assets, both manifests, release allowlist and LF source manifest'
