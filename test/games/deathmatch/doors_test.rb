require_relative '../../../lib/deathmatch/maps'
require_relative '../../../lib/deathmatch/doors'

module DeathmatchDoorsTest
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
    assert((expected - actual).abs < 0.000000001, "#{message}: expected #{expected}, got #{actual}")
  end

  def self.map(width: 4, height: 3, implicit: [[1, 1], [2, 1]], explicit: [])
    tiles = Array.new(width * height, '1')
    implicit.each { |x, y| tiles[x * height + y] = '-1' }
    runs = tiles.chunk { |token| token }.map { |token, cells| [token, cells.length] }
    GameRoomDeathmatch::Maps::Map.new({id: 'doors_test', name: 'Doors', width: width, height: height,
      tile_runs: runs, doors: explicit, ambient: [], entities: [], warnings: []})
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
    puts "Deathmatch doors: #{@tests.length} tests, #{@assertions} assertions, #{failures} failures"
    exit 1 unless failures.zero?
  end

  test('implicit doors preserve x-major integer centers in frozen definitions') do
    assert(defined?(GameRoomDeathmatch::Doors), 'door model is missing')
    doors = GameRoomDeathmatch::Doors.new(map(implicit: [[2, 0], [1, 2], [1, 1]]))
    equal([{x: 1, y: 1, label: 'default'}, {x: 1, y: 2, label: 'default'}, {x: 2, y: 0, label: 'default'}],
      doors.definitions, 'implicit cells were merged, reordered or transposed')
    assert(doors.definitions.frozen?, 'definition array can be changed')
    assert(doors.definitions.all? { |door| door.frozen? && door[:label].frozen? }, 'definition contents can be changed')
  end

  test('category six appends raw variants without replacing overlapping implicit records') do
    explicit = [{x: 3, y: 1, label: '1', category: 6}, {x: 1, y: 1, label: 'HDoor  ', category: 6}]
    doors = GameRoomDeathmatch::Doors.new(map(explicit: explicit))
    equal([{x: 1, y: 1, label: 'default'}, {x: 2, y: 1, label: 'default'},
      {x: 3, y: 1, label: '1'}, {x: 1, y: 1, label: 'HDoor  '}], doors.definitions,
      'category six order, raw label or overlapping record lost')
    assert(doors.definitions.all? { |door| door.frozen? && door[:label].frozen? }, 'explicit definitions are mutable')
    assert(!doors.definitions.last.equal?(explicit.last), 'runtime definition reuses the source record')
  end

  test('entry opens only newly entered cells and every kind starts closed') do
    doors = GameRoomDeathmatch::Doors.new(map(explicit: [{x: 3, y: 1, label: '1'}]))
    assert(doors.respond_to?(:open?) && doors.respond_to?(:enter), 'door entry state is missing')
    equal([false, false, false], (0...3).map { |index| doors.open?(index) }, 'some doors start open')
    equal([], doors.enter(0, 1), 'standing next to doors opened them')
    equal([0], doors.enter(0.5, 0.5), 'entry did not use integer-centered half-open cells')
    equal([true, false, false], (0...3).map { |index| doors.open?(index) }, 'adjacent door opened too')
    equal([], doors.enter(1.49, 1.49), 'open door emitted another opening')
    equal([1], doors.enter(1.5, 1), 'shared boundary did not enter the next cell')
    equal([2], doors.enter(3, 1), 'category six entry did not open')
    [-1, 3, nil, '0'].each { |index| equal(false, doors.open?(index), 'invalid index aliases an open door') }
  end

  test('host closes on the 101st 16ms step without refresh from repeated entry') do
    doors = GameRoomDeathmatch::Doors.new(map(implicit: [[1, 1]]))
    assert(doors.respond_to?(:advance), 'door host clock is missing')
    equal([0], doors.enter(1, 1), 'initial entry failed')
    100.times do
      equal([], doors.advance(0.016), 'door closed within its first 100 steps')
      equal([], doors.enter(1, 1), 'occupant refreshed an already open door')
    end
    assert(doors.open?(0), 'door closed before 1.616 seconds')
    equal([0], doors.advance(0.016), '101st step failed to close an occupied door')
    assert(!doors.open?(0), 'closed flag stayed open')
    equal([], doors.advance(10), 'closed door emitted repeated closing events')
    equal([0], doors.enter(1, 1), 'closed door cannot reopen immediately')
    equal([], doors.advance(1.615), 'reopened door closed one millisecond early')
    equal([0], doors.advance(0.001), 'reopened door did not get a fresh 1.616 second deadline')
  end

  test('invalid clock deltas cannot close or poison host doors') do
    [0, -1, Float::NAN, Float::INFINITY, -Float::INFINITY, nil, '1', Complex(1, 1)].each do |dt|
      doors = GameRoomDeathmatch::Doors.new(map(implicit: [[1, 1]]))
      doors.enter(1, 1)
      equal([], doors.advance(dt), "invalid delta #{dt.inspect} closed a door")
      assert(doors.open?(0), "invalid delta #{dt.inspect} changed its state")
      equal([0], doors.advance(1.616), "invalid delta #{dt.inspect} poisoned the next valid tick")
    end
  end

  test('state uses fixed-width lowercase hexadecimal with index zero in the low bit') do
    doors = GameRoomDeathmatch::Doors.new(map(width: 6, height: 1, implicit: (0...5).map { |x| [x, 0] }))
    assert(doors.respond_to?(:state), 'compact door state is missing')
    equal('00', doors.state, 'closed state lacks leading padding')
    [0, 2, 4].each { |x| doors.enter(x, 0) }
    equal('15', doors.state, 'door bits are not indexed from the least significant bit')
    [1, 3].each { |x| doors.enter(x, 0) }
    equal('1f', doors.state, 'mask is not compact lowercase hexadecimal')
    equal([0, 1, 2, 3, 4], doors.advance(1.616), 'closing indices are not stable definition indices')
    equal('00', doors.state, 'closing did not clear bits')
    empty = GameRoomDeathmatch::Doors.new(GameRoomDeathmatch::Maps.fetch('arena'))
    equal('', empty.state, 'doorless legacy arena should have an empty state')
    equal([], empty.definitions, 'legacy arena gained fabricated doors')
    [1, 4, 8, 9, 89].each do |count|
      model = GameRoomDeathmatch::Doors.new(map(width: count, height: 1, implicit: (0...count).map { |x| [x, 0] }))
      equal('0' * ((count + 3) / 4), model.state, "wrong mask width for #{count} doors")
      count.times { |x| model.enter(x, 0) }
      equal(((1 << count) - 1).to_s(16), model.state, "high door indices lost for #{count} doors")
    end
  end

  test('snapshot replacement changes every flag without starting guest timers') do
    doors = GameRoomDeathmatch::Doors.new(map(width: 6, height: 1, implicit: (0...5).map { |x| [x, 0] }))
    assert(doors.respond_to?(:apply_state), 'compact snapshot decoder is missing')
    doors.enter(0, 0)
    doors.advance(1.615)
    equal(true, doors.apply_state('15'), 'valid snapshot was rejected')
    equal([true, false, true, false, true], (0...5).map { |index| doors.open?(index) }, 'decoded door order differs')
    equal([], doors.advance(100), 'guest aged replicated doors or retained a stale local timer')
    equal('15', doors.state, 'snapshot did not survive guest time')
    equal(true, doors.apply_state('0a'), 'replacement snapshot was rejected')
    equal([false, true, false, true, false], (0...5).map { |index| doors.open?(index) }, 'snapshot was merged instead of replaced')
    equal(true, doors.apply_state('00'), 'all-closed snapshot was rejected')
    equal('00', doors.state, 'all-closed replacement failed')
    equal([0], doors.enter(0, 0), 'host entry after closed snapshot failed')
    equal([0], doors.advance(1.616), 'new local entry lost its host timer')
    empty = GameRoomDeathmatch::Doors.new(GameRoomDeathmatch::Maps.fetch('arena'))
    equal(true, empty.apply_state(''), 'empty legacy snapshot was rejected')
  end

  test('decoder rejects noncanonical masks atomically including nonzero unused high bits') do
    doors = GameRoomDeathmatch::Doors.new(map(width: 6, height: 1, implicit: (0...5).map { |x| [x, 0] }))
    invalid = ['', '1', '000', '20', '80', 'ff', '1F', '0A', 'gg', '-1', '+1', ' 1', "1\n", "1\0", '0x1',
      '0_1', '1.0', '１', "\xff0".b, '00'.encode('UTF-16LE'), nil, 0, false, [], {}, '0' * 10000]
    invalid.each do |value|
      doors.apply_state('15')
      equal(false, doors.apply_state(value), "invalid state #{value.inspect} was accepted")
      equal('15', doors.state, "invalid state #{value.inspect} partly changed flags")
    end
    doors.apply_state('00')
    doors.enter(0, 0)
    doors.advance(1.615)
    equal(false, doors.apply_state('ff'), 'invalid state accepted while host clock was active')
    equal([0], doors.advance(0.001), 'failed decoding cleared or refreshed the host timer')
    equal(true, doors.apply_state('1f'.b.freeze), 'canonical binary-source mask was rejected')
    equal('1f', doors.state, 'valid binary state did not round-trip')
    empty = GameRoomDeathmatch::Doors.new(GameRoomDeathmatch::Maps.fetch('arena'))
    [nil, '0', ' ', "\n"].each { |value| equal(false, empty.apply_state(value), 'doorless map accepted a nonempty or non-string mask') }
  end

  test('radar ray returns the nearest closed door rectangle intersection in world units') do
    doors = GameRoomDeathmatch::Doors.new(map)
    assert(doors.respond_to?(:ray_distance), 'door ray geometry is missing')
    near(0.5, doors.ray_distance(0, 1, 1, 0), 'east ray missed first door')
    near(0.5, doors.ray_distance(0, 1, 10, 0), 'non-unit ray changed world distance')
    near(0.5, doors.ray_distance(3, 1, -1, 0), 'west ray used definition order instead of nearest door')
    near(0.9, doors.ray_distance(1, -0.4, 0, 1), 'north ray missed bottom edge')
    near(0.5, doors.ray_distance(1, 2, 0, -1), 'south ray missed top edge')
    near(Math.sqrt(0.5), doors.ray_distance(0, 0, 1, 1), 'diagonal ray leaked at a corner')
    near(0.5, doors.ray_distance(0, 0.5, 1, 0), 'edge-tangent ray leaked')
    near(0.0, doors.ray_distance(1, 1, 1, 0), 'radar inside a closed door should be blocked')
    equal(Float::INFINITY, doors.ray_distance(0, 0, 1, 0), 'parallel nonintersecting ray was blocked')
    equal(Float::INFINITY, doors.ray_distance(0, 1, -1, 0), 'door behind origin blocked the ray')
    doors.enter(1, 1)
    near(1.5, doors.ray_distance(0, 1, 1, 0), 'open first door still blocked radar')
    doors.enter(2, 1)
    equal(Float::INFINITY, doors.ray_distance(0, 1, 1, 0), 'open doors still blocked radar')
    doors.advance(1.616)
    near(0.5, doors.ray_distance(0, 1, 1, 0), 'closed door did not block radar again')
    empty = GameRoomDeathmatch::Doors.new(GameRoomDeathmatch::Maps.fetch('arena'))
    equal(Float::INFINITY, empty.ray_distance(0, 0, 1, 0), 'door model added legacy wall or perimeter collision')
  end

  test('weapon rays stop on implicit and category six doors even while open') do
    doors = GameRoomDeathmatch::Doors.new(map(implicit: [[1, 1]], explicit: [{x: 2, y: 1, label: 'sdoor'}]))
    assert(doors.method(:ray_distance).parameters.include?([:key, :include_open]), 'weapon door ray mode is missing')
    doors.enter(1, 1)
    doors.enter(2, 1)
    equal(Float::INFINITY, doors.ray_distance(0, 1, 1, 0, include_open: false), 'radar mode blocked open doors')
    near(0.5, doors.ray_distance(0, 1, 1, 0, include_open: true), 'open implicit door let a shot pass')
    near(0.5, doors.ray_distance(3, 1, -1, 0, include_open: true), 'open category six door let a shot pass')
    doors.advance(1.616)
    near(0.5, doors.ray_distance(0, 1, 1, 0, include_open: true), 'closed implicit door let a shot pass')
    near(0.5, doors.ray_distance(3, 1, -1, 0, include_open: true), 'closed category six door let a shot pass')
  end

  test('projectiles leave their origin door but still hit the next adjacent door') do
    single = GameRoomDeathmatch::Doors.new(map(implicit: [[1, 1]]))
    [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1]].each do |dx, dy|
      equal(Float::INFINITY, single.ray_distance(1, 1, dx, dy, include_open: true), 'closed origin door self-blocked a departing projectile')
    end
    near(0.0, single.ray_distance(1, 1, 1, 0), 'weapon origin exception leaked into radar')
    single.enter(1, 1)
    equal(Float::INFINITY, single.ray_distance(1.49, 1, 1, 0, include_open: true), 'open origin door self-blocked a projectile')
    adjacent = GameRoomDeathmatch::Doors.new(map)
    near(0.5, adjacent.ray_distance(1, 1, 1, 0, include_open: true), 'origin exception ignored a neighboring door')
    near(0.5, adjacent.ray_distance(2, 1, -1, 0, include_open: true), 'westbound projectile ignored the neighboring door')
    adjacent.enter(1, 1)
    adjacent.enter(2, 1)
    near(0.5, adjacent.ray_distance(1, 1, 1, 0, include_open: true), 'open neighboring door failed to block the shot')
    near(0.0, adjacent.ray_distance(1.5, 1, -1, 0, include_open: true), 'half-open origin cell suppressed the door being entered')
    equal(Float::INFINITY, adjacent.ray_distance(1.5, 1, 1, 0, include_open: true), 'departed door edge self-blocked a projectile')
  end

  test('invalid coordinates and direction cannot open doors or create false ray hits') do
    doors = GameRoomDeathmatch::Doors.new(map)
    [Float::NAN, Float::INFINITY, -Float::INFINITY, nil, '1', Complex(1, 1)].each do |value|
      [[value, 1], [1, value]].each do |x, y|
        equal([], doors.enter(x, y), 'invalid entry coordinates were accepted')
        [false, true].each do |include_open|
          equal(Float::INFINITY, doors.ray_distance(x, y, 1, 0, include_open: include_open), 'invalid ray origin was accepted')
        end
      end
      [[value, 1], [1, value]].each do |dx, dy|
        equal(Float::INFINITY, doors.ray_distance(0, 1, dx, dy), 'invalid ray direction was accepted')
      end
    end
    equal(Float::INFINITY, doors.ray_distance(0, 1, 0, 0), 'stationary ray reported a hit')
    equal(Float::INFINITY, doors.ray_distance(0, 1, Float::MAX, Float::MAX), 'overflowed direction reported a hit')
    equal('0', doors.state, 'invalid geometry changed door state')
  end

  test('adjacent doors keep independent deadlines and overlapping records keep separate indices') do
    doors = GameRoomDeathmatch::Doors.new(map(explicit: [{x: 1, y: 1, label: 'adoor'}]))
    equal([0, 2], doors.enter(1, 1), 'overlapping explicit record replaced the default door')
    equal([], doors.advance(0.8), 'first doors closed early')
    equal([1], doors.enter(2, 1), 'adjacent door was opened together with its neighbor')
    equal([], doors.advance(0.815999), 'first deadline fired one microsecond early')
    equal([], doors.enter(1, 1), 'reentry emitted another opening')
    equal([0, 2], doors.advance(0.000001), 'adjacent or overlapping timers were grouped incorrectly')
    equal([false, true, false], (0...3).map { |index| doors.open?(index) }, 'neighbor did not retain its own open time')
    equal([], doors.advance(0.799), 'neighbor closed one millisecond early')
    equal([1], doors.advance(0.001), 'neighbor missed its own 1.616 second deadline')
  end

  test('shared map data stays untouched while sessions and their clocks remain isolated') do
    source = map(explicit: [{x: 3, y: 1, label: 'HDoor  '}])
    before = Marshal.dump(source)
    first, second = GameRoomDeathmatch::Doors.new(source), GameRoomDeathmatch::Doors.new(source)
    equal([0], first.enter(1, 1), 'first session failed to open')
    equal('1', first.state, 'first session flag missing')
    equal('0', second.state, 'opening leaked to a second session')
    second.apply_state('6')
    first.advance(1.615)
    equal('1', first.state, 'guest replacement leaked into host session')
    equal('6', second.state, 'host clock aged the guest')
    equal([0], first.advance(0.001), 'host deadline changed across guest update')
    equal('6', second.state, 'host closing leaked into guest state')
    first.enter(3, 1)
    first.ray_distance(0, 1, 1, 0)
    second.ray_distance(0, 1, 1, 0, include_open: true)
    equal(before, Marshal.dump(source), 'door operations mutated shared map data or initialized shared geometry')
    equal('0', GameRoomDeathmatch::Doors.new(source).state, 'new session inherited old open flags')
  end

  test('the entire catalog retains original doors plus explicit corrections') do
    expected = {
      'rtr_apartment' => 21, 'rtr_base' => 34, 'rtr_battle_field' => 32, 'rtr_bikemap' => 9,
      'rtr_randomness' => 6, 'rtr_deadlynight' => 8, 'rtr_building' => 9, 'rtr_buu420map1' => 89,
      'rtr_clocktower' => 25, 'rtr_club' => 36, 'rtr_destruction' => 6, 'rtr_destructionv2' => 6,
      'rtr_clocktower_wider' => 35,
      'rtr_house' => 31, 'rtr_justins_house' => 12, 'rtr_map_request_1' => 6, 'rtr_masonsplace' => 3,
      'rtr_newhousemap' => 7, 'rtr_outside' => 2, 'rtr_park' => 21, 'rtr_perilous' => 2,
      'rtr_something' => 12, 'rtr_cafe' => 3, 'rtr_corridor' => 12, 'rtr_hm2' => 11,
      'rtr_housemap' => 9, 'rtr_housemap2' => 7, 'rtr_the_kill_zone' => 13,
      'rtr_buu420map3' => 56, 'rtr_factory' => 32, 'rtr_watery' => 6
    }
    maps = GameRoomDeathmatch::Maps.all
    equal(44, maps.length, 'catalog no longer covers all originals, widened variant, courtyard and legacy')
    implicit_count, explicit_count, implicit_maps, door_maps = 0, 0, 0, 0
    labels = []
    maps.each do |source|
      before = Marshal.dump(source)
      host, guest = GameRoomDeathmatch::Doors.new(source), GameRoomDeathmatch::Doors.new(source)
      count = expected.fetch(source.id, 0)
      equal(count, host.definitions.length, "#{source.id}: wrong door count")
      implicit = (source.data[:tile_runs] || []).sum { |token, length| token == '-1' ? length : 0 }
      implicit_count += implicit
      explicit_count += source.doors.length
      implicit_maps += 1 if implicit > 0
      door_maps += 1 if count > 0
      labels.concat(source.doors.map { |door| door[:label] })
      equal(Array.new(count, false), (0...count).map { |index| host.open?(index) }, "#{source.id}: doors did not start closed")
      equal('0' * ((count + 3) / 4), host.state, "#{source.id}: wrong closed mask")
      equal(source.doors.map { |door| {x: door[:x], y: door[:y], label: door[:label]} },
        host.definitions.drop(implicit), "#{source.id}: explicit variants changed")
      host.definitions.each_with_index do |door, index|
        equal([index], host.enter(door[:x], door[:y]), "#{source.id}: door index does not match its cell")
      end
      equal(true, guest.apply_state(host.state), "#{source.id}: full mask did not decode")
      equal(host.state, guest.state, "#{source.id}: full mask did not round-trip")
      equal(Array.new(count, true), (0...count).map { |index| guest.open?(index) }, "#{source.id}: high door bits were lost")
      equal([], guest.advance(100), "#{source.id}: guest simulated replicated doors")
      equal((0...count).to_a, host.advance(1.616), "#{source.id}: not all host doors closed")
      equal(before, Marshal.dump(source), "#{source.id}: map changed during door simulation")
    end
    equal([526, 35, 30, 31], [implicit_count, explicit_count, implicit_maps, door_maps], 'corrected door inventory changed')
    equal(561, expected.values.sum, 'total door inventory changed')
    equal(%w[adoor default hdoor jbdoor1 jjbathdoor rdoor sdoor], labels.uniq.sort, 'corrected category six labels changed')
  end

  test('all two-digit masks accept exactly the five defined bits') do
    doors = GameRoomDeathmatch::Doors.new(map(width: 5, height: 1, implicit: (0...5).map { |x| [x, 0] }))
    256.times do |mask|
      value = mask.to_s(16).rjust(2, '0')
      before = doors.state
      equal(mask < 32, doors.apply_state(value), "five-door decoder accepted the wrong range at #{value}")
      if mask < 32
        equal(value, doors.state, 'valid compact mask changed on round-trip')
        equal((0...5).map { |index| mask[index] == 1 }, (0...5).map { |index| doors.open?(index) }, 'decoded bit order differs')
      else
        equal(before, doors.state, 'high-bit rejection changed state')
      end
    end
  end

  run
end
