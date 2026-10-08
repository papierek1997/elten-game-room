require_relative '../../../lib/deathmatch/maps'
require_relative '../../../lib/deathmatch/doors'
geometry_path = File.expand_path('../../../lib/deathmatch/echo_geometry.rb', __dir__)
require geometry_path if File.file?(geometry_path)

module DeathmatchEchoGeometryTest
  Map = Struct.new(:bounds, :walls)
  @tests = []
  @assertions = 0

  def self.assert(value, message)
    @assertions += 1
    raise message unless value
  end

  def self.equal(expected, actual, message)
    assert(expected == actual, "#{message}: expected #{expected.inspect}, got #{actual.inspect}")
  end

  def self.near(expected, actual, tolerance, message)
    assert((expected - actual).abs <= tolerance, "#{message}: expected #{expected}, got #{actual}")
  end

  def self.test(name, &block)
    @tests << [name, block]
  end

  def self.geometry
    assert(defined?(GameRoomDeathmatch::EchoGeometry), 'EchoGeometry is missing')
    GameRoomDeathmatch::EchoGeometry
  end

  def self.centered_foot
    model = geometry
    original = model.method(:foot_offset)
    model.define_singleton_method(:foot_offset) { |*| [0.0, 0.0] }
    yield
  ensure
    model.define_singleton_method(:foot_offset, original) if original
  end

  def self.reflections(map, heading: 0, step: 0, x: 0, y: 0, doors: nil)
    geometry.reflections(x, y, heading, step, map: map, doors: doors)
  end

  def self.run
    failures = 0
    @tests.each do |name, block|
      begin
        block.call
        puts "PASS #{name}"
      rescue StandardError => error
        failures += 1
        warn "FAIL #{name}: #{error.class}: #{error.message}\n#{error.backtrace.first(4).join("\n")}"
      end
    end
    puts "Deathmatch echo geometry: #{@tests.length} tests, #{@assertions} assertions, #{failures} failures"
    exit 1 unless failures.zero?
  end

  def self.doors_at(*points)
    data = Struct.new(:data, :height, :doors).new({}, 100,
      points.map { |x, y| {x: x, y: y, label: 'door'} })
    GameRoomDeathmatch::Doors.new(data)
  end

  def self.same_tap(expected, actual, message)
    equal(expected[:material], actual[:material], "#{message} material")
    near(expected[:delay], actual[:delay], 1e-12, "#{message} delay")
    near(expected[:gain], actual[:gain], 1e-12, "#{message} gain")
    expected[:position].zip(actual[:position]).each { |a, b| near(a, b, 1e-12, "#{message} direction") }
  end

  def self.horizontal_foot(result)
    right, up, back = result.fetch(:foot)
    distance = -1.58 / up
    [right * distance, -back * distance]
  end

  test('centered foot lateral wall matches the accepted delay and gain table') do
    centered_foot do
      [[0.5, 0.112, 5.4], [1, 0.432, 4.8], [2, 1.548, 3.1],
       [4, 4.767, -0.6], [8, 12.36, -5.7], [12, 20.3, -9.1]].each do |distance, ms, db|
        map = Map.new([-100, -100, distance, 100], [])
        taps = reflections(map).fetch(:taps)
        equal(1, taps.length, "#{distance} cells lateral count")
        near(ms / 1000.0, taps[0].fetch(:delay), 1.0 / 48_000, "#{distance} cells delay")
        actual_db = 20 * Math.log10(taps[0].fetch(:gain) * 10 ** (6 / 20.0))
        near(db, actual_db, 0.3, "#{distance} cells gain with +6 dB strength")
        equal(:wall, taps[0].fetch(:material), 'wall material')
      end
    end
  end

  test('centered foot front wall matches the accepted delay and gain table') do
    centered_foot do
      [[0.5, 0.112, 5.4], [1, 0.432, 4.8], [2, 1.548, 3.1],
       [4, 4.767, -0.6], [8, 12.36, -5.7], [12, 20.3, -9.1]].each do |distance, ms, db|
        result = reflections(Map.new([-100, -100, 100, distance], []))
        equal(1, result[:taps].length, "#{distance} cells front count")
        tap = result[:taps][0]
        near(ms / 1000.0, tap[:delay], 1.0 / 48_000, "#{distance} cells delay")
        near(db, 20 * Math.log10(tap[:gain]) + 6, 0.3, "#{distance} cells gain")
        expected_up = -0.79 / Math.hypot(0.79, distance * 0.35)
        near(expected_up, tap[:position][1], 1e-12, 'physical reflection elevation')
        assert(tap[:position][2] < 0, 'front reflection was rendered behind')
      end
    end
  end

  test('alternating feet and rotated heading retain the accepted gait in host coordinates') do
    map = Map.new([-100, -100, 100, 100], [])
    [0, 45, 90, 180, 270, 359].each do |heading|
      [0, 1, 2, 3].each do |step|
        result = reflections(map, heading: heading, step: step)
        right, front = horizontal_foot(result)
        near(step.even? ? -0.05 : 0.05, right, 1e-12, 'alternating lateral offset')
        near(0.25, front, 1e-12, 'forward heel offset')
        equal([], result[:taps], 'empty scene reflected')
        near(1.0, result[:foot].sum { |v| v * v }, 1e-12, 'unit dry direction')
      end
    end
  end

  test('a corridor is exactly the sum of independent first-order side walls') do
    [[2, 2], [4, 8], [0.5, 1]].each do |left, right|
      [0, 1].each do |step|
        west = reflections(Map.new([-left, -100, 100, 100], []), step: step)[:taps]
        east = reflections(Map.new([-100, -100, right, 100], []), step: step)[:taps]
        corridor = reflections(Map.new([-left, -100, right, 100], []), step: step)[:taps]
        equal(2, corridor.length, 'corridor has missing or higher-order taps')
        expected = (west + east).sort_by { |tap| -tap[:gain] }
        expected.zip(corridor).each { |a, b| same_tap(a, b, 'independent side wall') }
      end
    end
  end

  test('walking taps use the full image distance minus the actual dry distance') do
    [0, 90].each do |heading|
      [0, 1].each do |step|
        result = reflections(Map.new([-100, -100, 2, 100], []), heading: heading, step: step)
        lateral = step.even? ? -0.05 : 0.05
        fx, fy = heading.zero? ? [lateral, 0.25] : [0.25, -lateral]
        image_x = 2 * 2 * 0.35 - fx
        direct = Math.sqrt(fx * fx + fy * fy + 1.58 ** 2)
        reflected = Math.sqrt(image_x * image_x + fy * fy + 1.58 ** 2)
        tap = result[:taps].fetch(0)
        near((reflected - direct) / 343.0, tap[:delay], 1e-12, 'walking excess path')
        near(0.95 * direct / reflected, tap[:gain], 1e-12, 'walking distance attenuation')
        fraction = 0.7 / image_x
        near(-1.58 * fraction / Math.sqrt(0.7 ** 2 + (fy * fraction) ** 2 + (1.58 * fraction) ** 2),
          tap[:position][1], 1e-12, 'walking specular-point elevation')
      end
    end
  end

  test('a door follows open, closed and snapshot state changes without stale geometry') do
    map = Map.new([-100, -100, 100, 100], [])
    doors = doors_at([0, 2])
    closed = reflections(map, doors: doors)[:taps]
    equal(1, closed.length, 'closed panel tap')
    equal(:door, closed[0][:material], 'door material')
    wall = reflections(Map.new([-100, -100, 100, 100], [[-0.5, 1.5, 0.5, 2.5]]))[:taps][0]
    near(wall[:delay], closed[0][:delay], 1e-12, 'panel geometry changed')
    near(wall[:gain] / 0.95, closed[0][:gain], 1e-12, 'door gain leaves R(f) to the effect')
    equal([0], doors.enter(0, 2), 'open actual door')
    equal([], reflections(map, doors: doors)[:taps], 'open panel still reflects')
    equal([0], doors.advance(GameRoomDeathmatch::Doors::CLOSE_AFTER), 'close actual door')
    same_tap(closed[0], reflections(map, doors: doors)[:taps][0], 'reclosed door')
    assert(doors.apply_state('1'), 'apply open snapshot')
    equal([], reflections(map, doors: doors)[:taps], 'snapshot state was ignored')
  end

  test('open door cells cut a portal in wall rectangles, but retain the jambs and visible room beyond') do
    doors = doors_at([0, 2])
    map = Map.new([-100, -100, 100, 100], [[-10, 1.5, 10, 2.5]])
    closed = reflections(map, doors: doors)[:taps]
    equal([:door], closed.map { |tap| tap[:material] }, 'panel was doubled by static wall')
    doors.enter(0, 2)
    equal([], reflections(map, doors: doors)[:taps], 'open door still has a frontal wall')
    jambs = reflections(map, x: 0, y: 2, doors: doors)[:taps]
    equal(2, jambs.length, 'portal lost its two wall jambs')
    assert(jambs.all? { |tap| tap[:material] == :wall }, 'jamb is not wall material')
    rear_wall = Map.new([-100, -100, 100, 100], [[-10, 1.5, 10, 2.5], [-10, 5, 10, 6]])
    clear = reflections(Map.new([-100, -100, 100, 100], [[-10, 5, 10, 6]]))[:taps][0]
    same_tap(clear, reflections(rear_wall, doors: doors)[:taps][0], 'unblocked reflection through portal')
    doors.apply_state('0')
    equal([:door], reflections(rear_wall, doors: doors)[:taps].map { |tap| tap[:material] }, 'closed panel leaked a rear-wall tap')
  end

  test('negative door cells and both sides of a panel use the actual cell geometry') do
    doors = doors_at([-3, -2])
    map = Map.new([-100, -100, 100, 100], [[-3.5, -10, -2.5, 10]])
    [-5, -1].each do |x|
      result = reflections(map, x: x, y: -2, heading: x < -3 ? 90 : 270, doors: doors)
      equal([:door], result[:taps].map { |tap| tap[:material] }, 'wrong side or cell at panel face')
    end
    equal([0], doors.enter(-3.49, -1.51), 'negative cell uses floor(v + 0.5)')
    [-5, -1].each do |x|
      equal([], reflections(map, x: x, y: -2, heading: x < -3 ? 90 : 270, doors: doors)[:taps], 'negative open portal')
    end
  end

  test('an open boundary doorway does not reflect from its wall face') do
    doors = doors_at([0, 2])
    map = Map.new([-100, -100, 100, 1.5], [])
    equal([:door], reflections(map, doors: doors)[:taps].map { |tap| tap[:material] }, 'closed boundary material and count')
    doors.enter(0, 2)
    equal([], reflections(map, doors: doors)[:taps], 'open boundary face reflects')
  end

  test('front heel clamp retains clearance and reflection at 0.4 cell') do
    [0, 1].each do |step|
      map = Map.new([-100, -100, 100, 0.4], [])
      result = reflections(map, step: step)
      right, front = horizontal_foot(result)
      near(step.even? ? -0.05 : 0.05, right, 1e-12, 'clamp changed lateral offset')
      near(0.4 * 0.35 - 0.05, front, 1e-12, 'heel clearance')
      equal(1, result[:taps].length, 'close front tap disappeared')
      assert(result[:taps][0][:delay] >= 0, 'negative delay')
      assert(result[:taps][0][:position][2] < 0, 'close wall rendered behind')
    end
    door = doors_at([0, 1])
    map = Map.new([-100, -100, 100, 100], [])
    result = reflections(map, y: 0.1, doors: door)
    near(0.4 * 0.35 - 0.05, horizontal_foot(result)[1], 1e-12, 'closed-door heel clamp')
    door.enter(0, 1)
    near(0.25, horizontal_foot(reflections(map, y: 0.1, doors: door))[1], 1e-12, 'open-door clamp is stale')
  end

  test('a diagonal foot ray cannot cross a corner missed by the center front ray') do
    map = Map.new([-100, -100, 100, 100], [[0.1, 0.4, 1, 2]])
    result = reflections(map, step: 1)
    right, front = horizontal_foot(result)
    assert(right < 0.1 * 0.35 || front < 0.4 * 0.35, 'foot crossed a corner')
    assert(result[:foot].all?(&:finite?), 'clamped direction is invalid')
  end

  test('hidden and out-of-segment faces do not reflect') do
    near_wall = [2, -10, 3, 10]
    visible = reflections(Map.new([-100, -100, 100, 100], [near_wall]))[:taps]
    blocked = reflections(Map.new([-100, -100, 100, 100], [near_wall, [5, -10, 6, 10]]))[:taps]
    equal(1, blocked.length, 'hidden wall produced a tap')
    same_tap(visible[0], blocked[0], 'visible foreground wall')
    equal([], reflections(Map.new([-100, -100, 100, 100], [[2, 5, 3, 6]]))[:taps], 'infinite plane leaked past segment')
  end

  test('both the ear and foot paths must be unoccluded') do
    front_wall = [-10, 4, 10, 5]
    map = Map.new([-100, -100, 100, 100], [front_wall])
    target = reflections(map, step: 1)[:taps][0]
    point = [0.05 * 1.4 / (2.8 - 0.25), 1.4]
    [[0.0, 0.0], [0.05, 0.25]].each do |origin|
      cx, cy = origin.zip(point).map { |a, b| (a + b) / 2 / 0.35 }
      blocker = [cx - 0.001, cy - 0.001, cx + 0.001, cy + 0.001]
      taps = reflections(Map.new(map.bounds, [front_wall, blocker]), step: 1)[:taps]
      assert(taps.none? { |tap| (tap[:delay] - target[:delay]).abs < 1e-12 }, 'one blocked leg was ignored')
    end
  end

  test('range ends at twelve cells and adjacent coplanar rectangles do not double a face') do
    centered_foot do
      equal(1, reflections(Map.new([-100, -100, 12, 100], []))[:taps].length, 'range excluded twelve cells')
      equal([], reflections(Map.new([-100, -100, 12.01, 100], []))[:taps], 'range exceeded twelve cells')
      split = reflections(Map.new([-100, -100, 100, 100], [[2, -10, 3, 0], [2, 0, 3, 10]]))[:taps]
      whole = reflections(Map.new([-100, -100, 100, 100], [[2, -10, 3, 10]]))[:taps]
      equal(1, split.length, 'coplanar seam was doubled')
      same_tap(whole[0], split[0], 'merged coplanar face')
    end
  end

  test('only the eight strongest of ten independently visible faces survive') do
    walls = (1..10).map do |distance|
      plane = distance * 0.35
      point_y = 0.25 * plane / (2 * plane - 0.05) / 0.35
      [distance, point_y - 1e-5, distance + 1e-5, point_y + 1e-5]
    end.reverse
    expected = walls.flat_map { |wall| reflections(Map.new([-100, -100, 100, 100], [wall]), step: 1)[:taps] }
    equal(10, expected.length, 'cap fixture does not expose ten faces')
    actual = reflections(Map.new([-100, -100, 100, 100], walls), step: 1)[:taps]
    equal(8, actual.length, 'tap cap')
    expected.sort_by { |tap| -tap[:gain] }.first(8).zip(actual).each { |a, b| same_tap(a, b, 'strongest tap') }
  end

  test('east wall rotates from right to front with physical elevation') do
    centered_foot do
      map = Map.new([-100, -100, 2, 100], [])
      north = reflections(map, heading: 0)[:taps][0]
      east = reflections(map, heading: 90)[:taps][0]
      assert(north[:position][0] > 0 && east[:position][2] < 0, 'wrong horizontal direction')
      near(0, north[:position][2], 1e-12, 'right wall front component')
      near(0, east[:position][0], 1e-12, 'front wall right component')
      near(north[:position][0], -east[:position][2], 1e-12, 'heading sign or axis')
      near(north[:position][1], east[:position][1], 1e-12, 'heading changed elevation')
      near(1, east[:position].sum { |v| v * v }, 1e-12, 'unit tap direction')
    end
  end

  test('translated scenes and returned mutable vectors do not change later calls') do
    map = Map.new([-100, -100, 2, 100], [])
    expected = reflections(map)
    moved = Map.new(map.bounds.each_with_index.map { |v, i| v + (i.even? ? 23.8 : -17.3) }, [])
    actual = reflections(moved, x: 23.8, y: -17.3)
    same_tap(expected[:taps][0], actual[:taps][0], 'translated reflection')
    actual[:foot][0] = 999
    actual[:taps][0][:position][0] = 999
    equal(expected, reflections(map), 'returned vector changed later geometry')
    equal([-100, -100, 2, 100], map.bounds, 'map bounds were mutated')
  end

  test('real map wall portals use Doors definitions rather than treating every wall as solid') do
    tiles = Array.new(21 * 21, '1')
    21.times { |x| tiles[x * 21 + 10] = '0' }
    tiles[10 * 21 + 10] = '-1'
    map = GameRoomDeathmatch::Maps::Map.new({id: 'echo_portal', name: 'Echo portal', width: 21, height: 21,
      tile_runs: tiles.map { |tile| [tile, 1] }, doors: [], ambient: [], entities: [], warnings: []})
    doors = GameRoomDeathmatch::Doors.new(map)
    closed = reflections(map, x: 10, y: 8, doors: doors)[:taps]
    equal(1, closed.count { |tap| tap[:material] == :door }, 'real map missing door tap')
    doors.enter(10, 10)
    opened = reflections(map, x: 10, y: 8, doors: doors)[:taps]
    assert(opened.none? { |tap| tap[:material] == :door }, 'real map open door still reflects')
    assert(opened.none? { |tap| tap[:position][2] < -0.1 && tap[:position][0].abs < 0.1 }, 'real doorway closed by a wall')
  end

  test('200 deterministic walkable positions meet the real-map median budget') do
    maps = GameRoomDeathmatch::Maps.all.reject { |map| map.id == 'arena' }
    largest = maps.max_by { |map| map.width * map.height }
    complex = maps.max_by { |map| map.walls.length }
    [largest, complex].uniq.each do |map|
      random = Random.new(841)
      doors = GameRoomDeathmatch::Doors.new(map)
      positions = []
      100_000.times do
        x, y = random.rand(map.width), random.rand(map.height)
        positions << [x, y, random.rand(360), positions.length] if map.walkable?(x, y)
        break if positions.length == 200
      end
      equal(200, positions.length, 'benchmark could not find 200 walkable positions')
      positions.each { |x, y, heading, step| reflections(map, x: x, y: y, heading: heading, step: step, doors: doors) }
      samples = positions.map do |x, y, heading, step|
        start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        result = GameRoomDeathmatch::EchoGeometry.reflections(x, y, heading, step, map: map, doors: doors)
        elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
        assert(result[:taps].length <= 8, 'real map exceeds tap cap')
        (result[:taps].map { |tap| tap[:position] } + [result[:foot]]).each do |vector|
          assert(vector.all?(&:finite?), 'real map nonfinite direction')
          near(1, vector.sum { |v| v * v }, 1e-9, 'real map unit vector')
        end
        elapsed * 1000
      end.sort
      median = (samples[99] + samples[100]) / 2
      puts format('BENCH %s %sx%s walls=%d positions=200 median_ms=%.6f max_ms=%.6f Ruby=%s',
        map.id, map.width, map.height, map.walls.length, median, samples.last, RUBY_VERSION)
      assert(median < 2.0, "#{map.id}: #{median} ms median exceeds 2 ms")
    end
  end
end

DeathmatchEchoGeometryTest.run
