require 'digest'
require 'tmpdir'
require 'open3'
require 'rbconfig'
importer = File.expand_path('../../../tools/import-rtr-maps.rb', __dir__)
require importer if File.file?(importer)

maps_path = File.expand_path('../../../lib/deathmatch/maps.rb', __dir__)
require maps_path if File.file?(maps_path)

module DeathmatchMapsTest
  @tests = []
  @assertions = 0

  def self.assert(value, message)
    @assertions += 1
    raise message unless value
  end

  def self.equal(expected, actual, message)
    assert(expected == actual, "#{message}: expected #{expected.inspect}, got #{actual.inspect}")
  end

  def self.near(expected, actual, message)
    assert((expected - actual).abs < 0.000001, "#{message}: expected #{expected}, got #{actual}")
  end

  def self.test(name, &block)
    @tests << [name, block]
  end

  def self.run
    failures = 0
    @tests.each do |name, block|
      begin
        block.call
        puts "PASS #{name}"
      rescue StandardError => error
        failures += 1
        warn "FAIL #{name}: #{error.class}: #{error.message}"
      end
    end
    puts "Deathmatch maps: #{@tests.length} tests, #{@assertions} assertions, #{failures} failures"
    exit 1 unless failures.zero?
  end

  test('import keeps original labels, coordinates and x-major tile tokens') do
    assert(defined?(RTRMapImporter), 'RTR map importer is missing')
    raw = "\xEF\xBB\xBFOriginal Label  \r\n2\r\n1\r\n03\r\n0\r\n15\r\n01\r\n-1\r\n36\r\n-\r\n4\r\nAirLoop\r\n2\r\n1\r\n"
    data = RTRMapImporter.parse(raw, source_file: 'Case Map.dat')
    equal('Original Label  ', data[:name], 'label was normalized')
    equal('rtr_case_map', data[:id], 'stable source-based ID')
    equal([3, 2], [data[:width], data[:height]], 'maximum indices mistaken for dimensions')
    equal('03', data[:loot_header], 'loot header normalized')
    equal(%w[0 15 01 -1 36 -], data[:tile_runs].flat_map { |token, count| [token] * count }, 'grid changed or transposed')
    equal(%w[4 AirLoop 2 1], data[:entity_lines], 'tail changed')
    equal(Digest::SHA256.hexdigest(raw), data[:source_sha256], 'source fingerprint')
    equal(raw.b, RTRMapImporter.rebuild(data), 'source did not round-trip byte for byte')
  end

  test('invalid headers and truncated grids fail explicitly without repairing tokens') do
    ['', "name\n-1\n2\n0\n", "name\n2oops\n1\n0\n", "name\n100000\n100000\n0\n", "name\n1\n1\n0\n1\n"].each do |raw|
      rejected = false
      begin
        RTRMapImporter.parse(raw, source_file: 'bad.dat')
      rescue ArgumentError => error
        rejected = error.message.include?('bad.dat')
      end
      assert(rejected, 'invalid input did not produce a source-labelled validation error')
    end
    data = RTRMapImporter.parse("odd\n1\n1\n0\n-\n-11\n26\n0\n", source_file: 'odd.dat')
    equal(%w[- -11 26 0], data[:tile_runs].map(&:first), 'invalid tile was repaired')
    equal([[0, 0, '-'], [0, 1, '-11']], data[:warnings].select { |w| w[:code] == 'unsupported_tile' }.map { |w| [w[:x], w[:y], w[:token]] }, 'unrecognized cells were not reported with original coordinates')
  end

  test('object import preserves ambient sound labels and exposes unsupported tail records') do
    raw = "Objects\n1\n1\n0\n1\n1\n1\n1\n4\nAirLoop\n1\n0\n2\ncomputer2\n0\n1\n6\n0\n1\nhdoor\n6\n0\nbad\n1\nstrange\n4\nSOBJ8\n0\n0\n"
    data = RTRMapImporter.parse(raw, source_file: 'objects.dat')
    assert(data[:entities].is_a?(Array), 'entity metadata is missing')
    equal([4, 2, 6, 4], data[:entities].map { |e| e[:category] }, 'valid records after malformed data disappeared')
    equal(['AirLoop', 1, 0, 'deathmatch_ambient_airloop'], data[:ambient].first.values_at(:label, :x, :y, :asset), 'ambient position, label or asset changed')
    equal(['hdoor', 1, 0], data[:doors].first.values_at(:label, :x, :y), 'category 6 y,x coordinate order was lost')
    equal(%w[6 0 bad 1 strange], data[:warnings].find { |w| w[:code] == 'unparsed_entities' }[:tokens], 'malformed directives silently repaired or discarded')
    equal(raw.b, RTRMapImporter.rebuild(data), 'entity parsing changed original bytes')
  end

  test('grid geometry preserves integer cell centers and blocks complete player circles') do
    assert(defined?(GameRoomDeathmatch::Maps::Map), 'map geometry module is missing')
    raw = "Geometry\n3\n2\n0\n1\n1\n1\n1\n0\n1\n15\n-1\n36\n26\n-\n-11\n"
    map = GameRoomDeathmatch::Maps::Map.new(RTRMapImporter.parse(raw, source_file: 'geometry.dat'))
    equal([-0.5, -0.5, 3.5, 2.5], map.bounds, 'cell centers or outer bounds shifted')
    equal([4, 3], [map.width, map.height], 'dimensions')
    equal([1, 15, -1, 36, 26], [[0, 1], [2, 0], [2, 1], [2, 2], [3, 0]].map { |x, y| map.surface_at(x, y) }, 'surface IDs were renamed or transposed')
    equal('-', map.tile_at(3, 1), 'raw invalid tile lost')
    equal(nil, map.surface_at(3, 1), 'malformed surface silently repaired')
    equal(nil, map.surface_at(4, 0), 'outside map has a surface')
    assert(map.contains?(0, 0, 0.35), 'original cell zero is out of bounds')
    assert(!map.contains?(-0.2, 0, 0.35), 'body clips outer border')
    assert(map.contains?(1, 1), 'contains? incorrectly tests obstacles')
    assert(!map.walkable?(1, 1, 0), 'wall center is walkable')
    assert(!map.walkable?(0.3, 1, 0.35), 'player radius ignored at wall')
    assert(map.walkable?(0.1, 1, 0.35), 'clear circle blocked')
    assert(map.walkable?(0.2, 0.2, 0.35), 'circle corner clearance uses an oversized square')
    assert(map.walkable?(2, 1, 0.35), 'static door portal is closed')
    assert(!map.walkable?(3, 1, 0), 'unrecognized tile is walkable')
    assert(map.walls.include?([0.5, 0.5, 1.5, 1.5]), 'wall coordinates shifted')
    [[Float::NAN, 0, 0], [0, Float::INFINITY, 0], [0, 0, -1], [0, 0, Float::NAN], ['0', 0, 0]].each do |args|
      assert(!map.walkable?(*args), 'invalid coordinates or radius accepted')
      assert(!map.contains?(*args), 'bounds accepted invalid coordinates or radius')
    end
  end

  test('wall rays stop at obstacles and bounds without leaking through a corner') do
    map = GameRoomDeathmatch::Maps::Map.new(RTRMapImporter.parse("Ray\n3\n3\n0\n" + ([1] * 5 + [0] + [1] * 10).join("\n"), source_file: 'ray.dat'))
    assert(map.respond_to?(:wall_distance), 'wall-distance geometry is missing')
    near(0.5, map.wall_distance(0, 1, 1, 0), 'axis-aligned wall')
    near(0.5, map.wall_distance(0, 1, 10, 0), 'direction not normalized')
    near(0.5, map.wall_distance(0, 1, -1, 0), 'west map border')
    near(Math.sqrt(0.5), map.wall_distance(0, 0, 1, 1), 'diagonal ray leaked at wall corner')
    near(3.5, map.wall_distance(0, 0, 1, 0), 'clear path to east border')
    near(0, map.wall_distance(1, 1, 1, 0), 'ray inside wall')
    [[0, 0, 0, 0], [0, 0, Float::NAN, 1], [Float::INFINITY, 0, 1, 0], [-2, 0, 1, 0]].each do |args|
      equal(0.0, map.wall_distance(*args), 'invalid ray was not safely blocked')
    end
  end

  test('surface regions and wall rectangles coalesce without changing cells') do
    map = GameRoomDeathmatch::Maps::Map.new(RTRMapImporter.parse("Regions\n99\n99\n0\n" + ([0] * 5000 + [15] * 5000).join("\n"), source_file: 'regions.dat'))
    equal([[-0.5, -0.5, 49.5, 99.5]], map.walls, 'uniform wall area exploded into individual cells')
    equal([{surface: 15, bounds: [49.5, -0.5, 99.5, 99.5]}], map.surface_regions, 'surface region bounds or ID changed')
    assert(map.walls.frozen? && map.walls.first.frozen? && map.data[:tile_runs].first.frozen?, 'shared geometry remains mutable')
    near(0.5, map.wall_distance(50, 50, -1, 0), 'merged wall ray differs')
  end

  test('eight deterministic spawns share one reachable floor component even on tiny maps') do
    # Nine floor cells are sufficient for eight full-sized players.
    raw = "Spawns\n4\n4\n0\n" + Array.new(25) { |i| (i / 5).between?(1, 3) && (i % 5).between?(1, 3) ? 1 : 0 }.join("\n")
    map = GameRoomDeathmatch::Maps::Map.new(RTRMapImporter.parse(raw, source_file: 'spawns.dat'))
    assert(map.respond_to?(:spawns), 'spawn derivation is missing')
    equal(8, map.spawns.uniq.length, 'eight seats overlap')
    assert(map.spawns.all? { |x, y| map.walkable?(x, y, 0.35) }, 'spawn outside playable area')
    assert(map.spawns.combination(2).all? { |a, b| Math.hypot(a[0] - b[0], a[1] - b[1]) >= 0.7 }, 'player bodies overlap at spawn')
    equal(map.spawns, GameRoomDeathmatch::Maps::Map.new(RTRMapImporter.parse(raw, source_file: 'spawns.dat')).spawns, 'spawn derivation is nondeterministic')
    assert(map.spawns.frozen? && map.spawns.first.frozen?, 'spawn positions remain mutable')
    disconnected = "Rooms\n5\n2\n0\n" + ([1] * 3 + [0] * 3 + [1] * 12).join("\n")
    rooms = GameRoomDeathmatch::Maps::Map.new(RTRMapImporter.parse(disconnected, source_file: 'rooms.dat'))
    assert(rooms.spawns.all? { |x, _y| x >= 2 }, 'seats spawned in isolated rooms')
  end

  test('standalone importer generates deterministic runtime data and reports empty inputs') do
    Dir.mktmpdir('rtr-maps-', ENV['TMPDIR']) do |directory|
      File.binwrite(File.join(directory, 'z.dat'), "Zebra\n2\n2\n0\n" + ([1] * 9).join("\n"))
      File.binwrite(File.join(directory, 'a.dat'), "Apple\n2\n2\n0\n" + ([15] * 9).join("\n"))
      File.binwrite(File.join(directory, 'empty.dat'), '')
      output = File.join(directory, 'maps_data.rb')
      tool = File.expand_path('../../../tools/import-rtr-maps.rb', __dir__)
      text, status = Open3.capture2e(RbConfig.ruby, tool, directory, output)
      assert(status.success? && File.file?(output), "importer did not emit runtime data: #{text}")
      first = File.binread(output)
      sandbox = Module.new
      sandbox.module_eval(first, output)
      data = sandbox.const_get(:GameRoomDeathmatch).const_get(:MapData)
      equal(%w[Apple Zebra], data::RECORDS.map { |record| record[:name] }, 'catalog not name-sorted')
      equal(['empty.dat'], data::REJECTED.map { |record| record[:source_file] }, 'empty file silently skipped')
      text, status = Open3.capture2e(RbConfig.ruby, tool, directory, output, '--check')
      assert(status.success?, "unchanged import check failed: #{text}")
      equal(first, File.binread(output), 'check rewrote runtime data')
      File.binwrite(File.join(directory, 'z.dat'), "Changed\n2\n2\n0\n" + ([1] * 9).join("\n"))
      _text, status = Open3.capture2e(RbConfig.ruby, tool, directory, output, '--check')
      assert(!status.success?, 'stale generated data passed --check')
      equal(first, File.binread(output), 'failed check overwrote data')
    end
  end

  test('legacy arena keeps exact old bounds, pillars and eight spawn coordinates') do
    assert(GameRoomDeathmatch::Maps.respond_to?(:fetch), 'map lookup is missing')
    map = GameRoomDeathmatch::Maps.fetch
    equal('arena', map.id, 'omitted map no longer resolves to legacy arena')
    assert(map.equal?(GameRoomDeathmatch::Maps.fetch('arena')), 'legacy lookup creates differing maps')
    equal([0.0, 0.0, 32.0, 24.0], map.bounds, 'legacy bounds changed')
    equal([[9.0, 7.0, 11.0, 9.0], [21.0, 15.0, 23.0, 17.0], [14.0, 11.0, 18.0, 13.0]], map.walls, 'legacy pillars changed')
    equal([[2.0, 2.0], [30.0, 22.0], [2.0, 22.0], [30.0, 2.0], [16.0, 2.0], [16.0, 22.0], [2.0, 12.0], [30.0, 12.0]], map.spawns, 'legacy spawns changed')
    assert(!map.walkable?(8.7, 8, 0.35), 'legacy circle collides incorrectly')
    assert(map.walkable?(8.6, 8, 0.35), 'legacy circle clearance changed')
    assert(map.spawns.all? { |x, y| map.walkable?(x, y, 0.35) }, 'legacy spawns unsafe')
    near(7.0, map.wall_distance(2, 8, 1, 0), 'legacy hitscan geometry changed')
    equal(nil, map.surface_at(2, 8), 'legacy arena falsely claims an RTR material')
    unknown_rejected = false
    begin
      GameRoomDeathmatch::Maps.fetch('unknown')
    rescue KeyError
      unknown_rejected = true
    end
    assert(unknown_rejected, 'unknown map silently falls back to a different arena')
  end

  test('catalog includes every nonempty original with byte-faithful data and safe eight-seat geometry') do
    assert(GameRoomDeathmatch::Maps.respond_to?(:all), 'complete map catalog is missing')
    maps = GameRoomDeathmatch::Maps.all
    equal(44, maps.length, 'original maps, widened variant, courtyard or separate legacy arena missing')
    equal(44, maps.map(&:id).uniq.length, 'duplicate names overwrote maps')
    equal(maps.sort_by { |map| [map.name.downcase, map.id] }.map(&:id), maps.map(&:id), 'map choices not alphabetic by original label')
    equal(['map.dat'], GameRoomDeathmatch::Maps.rejected.map { |entry| entry[:source_file] }, 'empty original not explicitly reported')
    equal('arena', GameRoomDeathmatch::Maps.fetch('rtr_arena').name, 'original arena label changed')
    equal([300, 30], [GameRoomDeathmatch::Maps.fetch('rtr_arena').width, GameRoomDeathmatch::Maps.fetch('rtr_arena').height], 'original rectangular arena replaced by legacy geometry')
    equal('The Village Of Coolness', GameRoomDeathmatch::Maps.fetch('rtr_buu420map3').name, 'filename replaced display label')
    equal(500, GameRoomDeathmatch::Maps.fetch('rtr_the_actual_rode_to_rage').width, 'largest map cropped')
    equal(2, maps.count { |map| map.name == 'destruction' }, 'duplicate original labels collapsed')
    originals = maps.select { |map| map.data && map.data[:source_sha256] && !map.data[:generation] }
    equal(41, originals.length, 'imported original catalog changed')
    originals.each do |map|
      data = map.data
      raw = RTRMapImporter.rebuild(data)
      equal(data[:source_sha256], Digest::SHA256.hexdigest(raw), "#{map.id}: original data changed")
      if ENV['RTR_MAP_SOURCE']
        equal(File.binread(File.join(ENV.fetch('RTR_MAP_SOURCE'), data[:source_file])), raw, "#{map.id}: actual source differs")
      end
      equal(8, map.spawns.uniq.length, "#{map.id}: missing distinct seats")
      assert(map.spawns.all? { |x, y| map.walkable?(x, y, 0.35) }, "#{map.id}: unsafe spawn")
      assert(map.spawns.combination(2).all? { |a, b| Math.hypot(a[0] - b[0], a[1] - b[1]) >= 0.7 }, "#{map.id}: overlapping player circles")
      assert(map.spawns.all? { |x, y| [map.wall_distance(x, y, 1, 0), map.wall_distance(x, y, 0, -1)].all? { |distance| distance.finite? && distance >= 0.35 } }, "#{map.id}: spawn intersects hitscan geometry")
    end
    equal(3, originals.sum { |map| map.data[:tile_runs].sum { |token, count| token == '-' ? count : 0 } }, 'malformed original tiles repaired')
    assert(maps.frozen?, 'shared catalog mutable')
  end

  test('catalog metadata does not expand grids before geometry is requested') do
    data = RTRMapImporter.parse("Lazy\n2\n2\n0\n" + ([15] * 9).join("\n"), source_file: 'lazy.dat')
    map = GameRoomDeathmatch::Maps::Map.new(data)
    equal(['rtr_lazy', 'Lazy', 3, 3, [-0.5, -0.5, 2.5, 2.5]], [map.id, map.name, map.width, map.height, map.bounds], 'lazy metadata changed')
    assert(!map.instance_variable_defined?(:@tiles), 'menu metadata eagerly expanded a grid')
    equal(15, map.surface_at(1, 1), 'lazy material lookup failed')
    equal([], map.walls, 'lazy walls failed')
    assert(map.instance_variable_defined?(:@tiles), 'geometry never initialized')
  end

  test('circle contact blocks equally on every side of a wall') do
    raw = "Contact\n2\n2\n0\n" + ([1] * 4 + [0] + [1] * 4).join("\n")
    map = GameRoomDeathmatch::Maps::Map.new(RTRMapImporter.parse(raw, source_file: 'contact.dat'))
    [[0.25, 1], [1.75, 1], [1, 0.25], [1, 1.75]].each do |x, y|
      assert(!map.walkable?(x, y, 0.25), 'circle touching a wall was accepted on one side')
    end
  end

  run
end
