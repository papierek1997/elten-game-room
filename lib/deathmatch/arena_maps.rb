require_relative 'hill'

module GameRoomDeathmatch
  module ArenaMaps
    # A deliberately small symmetric arena for the first objective mode.
    # Integer cells share the geometry of the imported maps; the zone is 10x10.
    def self.hill
      tiles = 40.times.flat_map do |x|
        40.times.map do |y|
          wall = ([9, 30].include?(x) && (5..12).cover?(y)) ||
            ([9, 30].include?(y) && (27..34).cover?(x))
          wall ? '0' : '1'
        end
      end
      runs = []
      tiles.each do |tile|
        runs.last && runs.last[0] == tile ? runs.last[1] += 1 : runs << [tile, 1]
      end
      {id: Hill::MAP_ID, name: 'Courtyard', width: 40, height: 40, tile_runs: runs,
        ambient: [[14.5, 14.5], [14.5, 24.5], [24.5, 14.5], [24.5, 24.5]].map { |x, y|
          {asset: 'deathmatch_ambient_scifi1', x: x, y: y} }, entities: [], doors: [], warnings: [],
        loot_header: '6', source_file: 'Power Games courtyard'}
    end
  end
end
