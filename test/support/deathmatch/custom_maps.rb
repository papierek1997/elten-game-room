require 'json'
require 'zlib'
require 'base64'
require 'digest'
require_relative '../assertions'
require_relative '../../../lib/deathmatch/map_editor/document'
require_relative '../../../lib/deathmatch/custom_maps'

module CustomMapFixture
  extend GameRoomTest::Assertions
  module_function

  def document(name: 'Custom arena', width: 24, height: 20)
    map = GameRoomDeathmatch::MapEditor::Document.new(name: name, width: width, height: height, loot: 2)
    map.fill_unused('1')
    map.fill_column(width / 2, '0')
    map.paint(width / 2, height / 2, '2')
    map.toggle_door(width / 2, height / 2)
    map.add_ambient(3, 3, GameRoomDeathmatch::Audio::AMBIENT_IDS.first)
    map
  end

  def payload(value)
    Base64.strict_encode64(Zlib::Deflate.deflate(JSON.generate(value)))
  end

  def identity(value)
    'custom:' + Digest::SHA256.hexdigest(JSON.generate(value))[0, 32]
  end

  def geometry(map)
    Digest::SHA256.hexdigest(JSON.generate([map.width, map.height, map.data[:tile_runs],
      map.entities, map.doors, map.ambient, map.spawns, map.walls, map.surface_regions]))
  end
end
