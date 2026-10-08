require 'digest'
require 'json'
require_relative '../../../lib/deathmatch/weapons'

def assert(condition, message)
  raise message unless condition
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

AUDIO_IDS = %w[mk14 m60 soss90 mg4 fists doom90 shotgun mp5 ak47 knife m16 mj420 uncle_susi bow revolver sniper throwing_knives].freeze
WEAPON_NAME_SHA256 = {
  'rtr_weapon_name_mk14' => 'ef2957055f9bb9b7a21210d9f9d6112bd98453ebfa29bcee96d6e6ee5355331d',
  'rtr_weapon_name_m60' => '2c5cc9f09d73a685d8aed124395ad2e3e5b4956ca40c9c866b16bafcd9fcc62a',
  'rtr_weapon_name_soss90' => '5442a48fee5cf6c52a5180b3fe5be33a4cfab040be8eb106208fb5f4cfc15335',
  'rtr_weapon_name_mg4' => '3837aaccde7b7dcf2491de41c0909f31fb83776cedcbd3b35638e51bcccd3bb4',
  'rtr_weapon_name_fists' => '91e7f69a41559d398515c15cf2f63a26b3dff72c58a14a62c8806dff55f0e705',
  'rtr_weapon_name_doom90' => 'eeb0a6a053b874833e28571d48e0ab13b0c569f892c5d48c0cce1f0fb14228bc',
  'rtr_weapon_name_shotgun' => 'e759bd85c4b2c4c46bd82855db12e17dfad7dfd4f04ef3b17c08f38014d91993',
  'rtr_weapon_name_mp5' => '78ed281b6472b2050a6857eb03488e790a10e54180fe20218e54850ad1d29a49',
  'rtr_weapon_name_ak47' => '1bbcadfaaffd5d38175c5f523ebeebf95f0ddcd05be9026c8e2c5c86fcfdb7aa',
  'rtr_weapon_name_knife' => '4ac03449452e5cf327702b7e0601723d674f7c95846d11c9102e95b13242a79f',
  'rtr_weapon_name_m16' => '423f76d52b026cd4cb7decc1ece6dfdc4a95c920db509e8f2eb910169f4fd8e4',
  'rtr_weapon_name_mj420' => 'd565ee123b94e7cff54fc10b4623f7dade67e54429e933624ad7aa4b24cc6842',
  'rtr_weapon_name_uncle_susi' => 'dbe8b8ed9e84783b50683afd8e76e6cd59889fb9c286a5038b432bac17c995e8',
  'rtr_weapon_name_bow' => 'd8bc26bbb6ed4772cc159c66bb948471c5b49e7c44902e728fa73592c5e5f41b',
  'rtr_weapon_name_revolver' => '4d34f5d10c6f66597a07b1a42ae2c14a1f2ca1ed518baf748e50b2ada07d8475',
  'rtr_weapon_name_sniper' => '46ce0e80f90c978637c78f4f9007577ea201a4c309492facb378948052348417',
  'rtr_weapon_name_throwing_knives' => 'd82714d1794002157cf6d5d3d3c746a492b723fb90188f562be82bf4cb79c0dd'
}.freeze

definitions = GameRoomDeathmatch::Weapons::DATA
assert(definitions.length == 17, 'Expected exactly 17 Deathmatch weapons')
assert(definitions.map(&:id) == (0..16).to_a, 'Deathmatch weapon IDs must be ordered from 0 through 16')
assert(definitions.map(&:audio_id) == AUDIO_IDS, 'Deathmatch weapon audio IDs do not match the prepared recordings')
assets = definitions.map { |definition| "rtr_weapon_name_#{definition.audio_id}" }
assert(WEAPON_NAME_SHA256.keys == assets, 'Weapon-name hashes do not match the weapon asset mapping')

assets.each do |asset|
  bytes = read.call("Audio/#{asset}.opus")
  digest = Digest::SHA256.hexdigest(bytes)
  assert(digest == WEAPON_NAME_SHA256.fetch(asset), "Weapon-name recording SHA-256 mismatch for #{asset}: #{digest}")

  packets = []
  packet = +''.b
  offset = 0
  while offset < bytes.bytesize
    assert(bytes.bytesize >= offset + 27 && bytes.byteslice(offset, 4) == 'OggS', "#{asset} is not a well-formed Ogg stream")
    assert(bytes.getbyte(offset + 4) == 0, "#{asset} has an unsupported Ogg version")
    continued = (bytes.getbyte(offset + 5) & 1) != 0
    assert(continued == !packet.empty?, "#{asset} has an invalid Ogg packet continuation")
    segments = bytes.byteslice(offset + 27, bytes.getbyte(offset + 26)).to_s.bytes
    body = offset + 27 + segments.length
    assert(segments.length == bytes.getbyte(offset + 26) && bytes.bytesize >= body + segments.sum, "#{asset} has a truncated Ogg page")
    segments.each do |length|
      packet << bytes.byteslice(body, length)
      body += length
      next if length == 255
      packets << packet
      packet = +''.b
    end
    offset = body
  end
  assert(packet.empty?, "#{asset} has an unfinished Ogg packet")
  head = packets.first.to_s
  assert(head.bytesize >= 19 && head.start_with?('OpusHead'), "#{asset} does not start with an OpusHead packet")
  assert(head.getbyte(9) == 1, "#{asset} is not mono")
  assert(head.byteslice(12, 4).unpack1('V') == 48_000, "#{asset} was not authored at 48 kHz")
end

manifest = (defined?(BinaryRulesLoad) && BinaryRulesLoad.instance_variable_get(:@metadata)) || JSON.parse(read.call('manifest.json'))
app = read.call('__app.rb')
embedded = JSON.parse(app.split('=begin Elten3AppInfo', 2).last.split('=end Elten3AppInfo', 2).first)
registrations = [manifest, embedded].map { |metadata| metadata.fetch('required_assets').fetch('sounds') }
registrations.each_with_index do |sounds, index|
  label = index.zero? ? 'manifest.json' : '__app.rb'
  assets.each do |asset|
    assert(sounds.count(asset) == 1, "#{label} has a missing or duplicated weapon-name registration: #{asset}")
    assert(sounds.none? { |sound| sound.start_with?("#{asset}.") }, "#{label} registers a weapon-name asset with a file extension: #{asset}")
  end
  names = sounds.select { |sound| sound.start_with?('rtr_weapon_name_') }
  assert(names == assets, "#{label} has unexpected or unordered weapon-name registrations")
  spawn = sounds.index('rtr_present_spawn')
  assert(spawn && sounds[spawn + 1, assets.length] == assets, "#{label} must register weapon names directly after rtr_present_spawn")
  assert(sounds[spawn + assets.length + 1] == 'rtr_weapon_1_fire', "#{label} must keep rtr_weapon_1_fire after the weapon-name block")
end
assert(registrations.map { |sounds| sounds.index(assets.first) }.uniq.length == 1, 'Weapon-name registration positions differ between manifests')
puts 'PASS Deathmatch weapon-name assets: 17 ordered mappings, prepared SHA-256 hashes, Ogg Opus 48 kHz mono, both manifests registered'
