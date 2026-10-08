require 'json'
require_relative '../../../lib/deathmatch/audio'
root = File.expand_path('../../..', __dir__)
manifest = JSON.parse(File.read(File.join(root, 'manifest.json'), encoding: 'UTF-8'))
source = File.read(File.join(root, '__app.rb'), encoding: 'UTF-8')
embedded = JSON.parse(source[/=begin Elten3AppInfo\s*(.*?)=end Elten3AppInfo/m, 1])
GameRoomDeathmatch::Audio::ASSETS.each do |asset|
  [manifest, embedded].each do |data|
    raise "Deathmatch sound absent from manifest: #{asset}" unless data.fetch('required_assets').fetch('sounds').include?(asset)
  end
  path = File.join(root, 'Audio', "#{asset}.opus")
  raise "Missing or invalid Opus: #{asset}" unless File.binread(path, 128).include?('OpusHead')
end
raise 'Missing RTR provenance notice' unless File.file?(File.join(root, 'LICENSES/RTR-DEATHMATCH.txt'))
puts "PASS Deathmatch audio package declarations: #{GameRoomDeathmatch::Audio::ASSETS.length} Opus assets in both manifests"
