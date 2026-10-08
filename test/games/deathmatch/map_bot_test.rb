require_relative '../../../lib/deathmatch/bot'

module DeathmatchMapBotTest
  @tests = []
  @assertions = 0

  class Map
    attr_reader :width, :height, :spawns, :queries, :bounds

    def initialize(width:, height:, spawns:, walls: [], origin: 0.0)
      @width, @height, @spawns, @walls = width, height, spawns, walls
      @bounds = [origin, origin, width + origin, height + origin]
      @queries = 0
    end

    def walkable?(x, y, radius)
      @queries += 1
      return false unless x >= bounds[0] + radius && y >= bounds[1] + radius && x <= bounds[2] - radius && y <= bounds[3] - radius
      @walls.none? do |left, bottom, right, top|
        Math.hypot(x - [[x, left].max, right].min, y - [[y, bottom].max, top].min) <= radius
      end
    end

    def wall_distance(x, y, dx, dy)
      distances = []
      distances << (bounds[2] - x) / dx if dx > 0
      distances << (bounds[0] - x) / dx if dx < 0
      distances << (bounds[3] - y) / dy if dy > 0
      distances << (bounds[1] - y) / dy if dy < 0
      @walls.each do |left, bottom, right, top|
        near, far = 0.0, Float::INFINITY
        [[x, dx, left, right], [y, dy, bottom, top]].each do |origin, direction, low, high|
          if direction.abs < 0.000000001
            far = -1.0 if origin < low || origin > high
          else
            first, last = [(low - origin) / direction, (high - origin) / direction].sort
            near, far = [near, first].max, [far, last].min
          end
        end
        distances << near if near <= far
      end
      distances.min
    end
  end

  def self.assert(value, message)
    @assertions += 1
    raise message unless value
  end

  def self.test(name, &block)
    @tests << [name, block]
  end

  def self.run
    failures = 0
    @tests.each do |name, block|
      next if ENV['BOT_TEST'] && !name.include?(ENV['BOT_TEST'])
      begin
        block.call
        puts "PASS #{name}"
      rescue StandardError => error
        failures += 1
        warn "FAIL #{name}: #{error.class}: #{error.message}"
      end
    end
    puts "Deathmatch map bot: #{@assertions} assertions, #{failures} failures"
    exit 1 unless failures.zero?
  end

  def self.patrol(engine, ticks)
    bot = GameRoomDeathmatch::Bot.new(0)
    engine.players[1].shield_left = 1000.0
    ticks.times do
      before = engine.players.map(&:to_a)
      input = bot.input(engine, 0.05)
      assert(before == engine.players.map(&:to_a), 'bot mutated players instead of returning ordinary input')
      assert(input.values_at(:forward, :strafe, :turn).compact.all? { |v| v.finite? && v.between?(-1, 1) }, 'navigation returned invalid controls')
      engine.step(0.05, inputs: {0 => input})
      assert(engine.players.all? { |p| engine.walkable?(p.x, p.y) }, 'navigation escaped the selected map')
      yield engine.players[0] if block_given?
    end
  end

  test('patrol uses selected map spawns outside the legacy arena') do
    map = Map.new(width: 80, height: 12, spawns: [[40.5, 4.5], [70.5, 4.5]])
    engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
    farthest = 0.0
    patrol(engine, 160) { |p| farthest = [farthest, p.x].max }
    assert(farthest > 65, "bot still heads for legacy patrol coordinates: farthest x=#{farthest}")
  end

  test('patrol takes a collision-safe detour through an alternating maze') do
    map = Map.new(width: 20, height: 14, spawns: [[2.5, 2.5], [17.5, 2.5]],
      walls: [[6, 0, 7, 10], [13, 4, 14, 14]])
    engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
    reached = false
    patrol(engine, 600) { |p| reached ||= Math.hypot(p.x - 17.5, p.y - 2.5) < 1.0 }
    assert(reached, "bot remained stuck instead of routing around walls: #{engine.players[0].to_a.first(2)}")
  end

  test('respawning discards the old maze route and releases held inputs') do
    map = Map.new(width: 60, height: 14, spawns: [[40.5, 2.5], [57.5, 2.5], [43.5, 2.5], [57.5, 12.5]],
      walls: [[46, 0, 47, 10], [53, 4, 54, 14]])
    engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
    bot = GameRoomDeathmatch::Bot.new(0)
    engine.players[1].shield_left = 1000
    80.times { engine.step(0.05, inputs: {0 => bot.input(engine, 0.05)}) }
    player = engine.players[0]
    engine.players[1].x, engine.players[1].y = 40.5, 2.5
    player.health, player.respawn_left = 0, 0.05
    assert(bot.input(engine, 0.05) == {}, 'dead bot kept moving')
    engine.step(0.05)
    assert([player.x, player.y] == [57.5, 12.5], 'test did not exercise a different respawn')
    assert(bot.input(engine, 0.05) == {}, 'respawn did not release held controls')
    reached = false
    900.times do
      engine.step(0.05, inputs: {0 => bot.input(engine, 0.05)})
      reached ||= player.x < 45
    end
    assert(reached, "respawn followed a stale path through walls: #{player.to_a.first(2)}")
  end

  test('integer-centered RTR cells preserve one-tile corridors') do
    map = Map.new(width: 8, height: 8, spawns: [[1.0, 1.0], [1.0, 6.0]], origin: -0.5,
      walls: [[-0.5, -0.5, 7.5, 0.5], [-0.5, 0.5, 0.5, 7.5], [5.5, 0.5, 7.5, 7.5],
        [0.5, 1.5, 4.5, 5.5], [0.5, 6.5, 5.5, 7.5]])
    engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
    reached = false
    patrol(engine, 480) { |p| reached ||= Math.hypot(p.x - 1, p.y - 6) < 0.8 }
    assert(reached, 'pathfinding used tile corners instead of RTR cell centers')
  end

  test('unreachable huge maps have bounded search slices and retry backoff') do
    map = Map.new(width: 100_000, height: 100_000, spawns: [[2.5, 2.5], [30.5, 2.5]],
      walls: [[8, 0, 9, 100_000]])
    engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
    engine.players[1].shield_left = 1000
    bot = GameRoomDeathmatch::Bot.new(0)
    queries = []
    220.times do
      before = map.queries
      bot.input(engine, 0.05)
      queries << map.queries - before
    end
    assert(queries.max <= 2100, "one input scanned too much of the map: #{queries.max} collision queries")
    assert(queries.any? { |n| n > 100 }, 'test never exercised pathfinding')
    assert(queries.each_cons(15).any? { |slice| slice.all? { |n| n <= 33 } }, 'failed searches restart on every frame without backoff')
    puts "SEARCH BUDGET: max #{queries.max} collision probes per input on a 100000-by-100000 map"
  end

  def self.match(map, count: 2, limit: 12_000)
    engine = GameRoomDeathmatch::Engine.new(player_count: count, map: map)
    bots = count.times.map { |seat| GameRoomDeathmatch::Bot.new(seat) }
    kills, ticks = [], 0
    limit.times do |tick|
      inputs = bots.each_with_index.to_h { |bot, seat| [seat, bot.input(engine, 0.05)] }
      engine.step(0.05, inputs: inputs)
      kills.concat(engine.drain_kills)
      assert(engine.players.each_with_index.all? do |p, seat|
        weapon = engine.weapon(seat)
        ammo_valid = weapon.fire_mode == :melee ? p.ammo == -1 : p.ammo.between?(0, weapon.magazine_size)
        clips_valid = weapon.fire_mode == :melee ? engine.inventories[seat].clips == -1 : engine.inventories[seat].clips >= 1
        engine.walkable?(p.x, p.y) && p.health >= 0 && ammo_valid && clips_valid
      end, 'map match escaped combat bounds')
      ticks = tick + 1
      break if engine.players.any? { |player| player.kills >= 10 }
    end
    assert(engine.players.any? { |p| p.kills >= 10 }, "map match stalled: ticks=#{ticks}, kills=#{engine.players.map(&:kills)}, positions=#{engine.players.map { |p| [p.x, p.y] }}")
    assert(kills.length == engine.players.sum(&:kills) && kills.length == engine.players.sum(&:deaths), 'scores differ from normal engine kill events')
    assert(kills.map { |kill| kill[:id] } == (1..kills.length).to_a, 'kill event IDs repeat or have gaps')
    puts "MAP MATCH #{map.respond_to?(:id) ? map.id : 'custom maze'}: #{count} seats, #{ticks} ticks, kills=#{engine.players.map(&:kills)}"
    [engine.snapshot, kills, ticks]
  end

  test('maze bots finish deterministic full matches through normal engine inputs') do
    map = Map.new(width: 20, height: 14, spawns: [[2.5, 2.5], [17.5, 2.5]],
      walls: [[6, 0, 7, 10], [13, 4, 14, 14]])
    assert(match(map) == match(map), 'same map and inputs did not produce a deterministic match')
  end

  if ENV['RTR_MAP_SOURCE']
    require_relative '../../../lib/deathmatch/maps'
    require_relative '../../../tools/import-rtr-maps'
    %w[sizemap corridor arena].each do |id|
      test("original RTR #{id} completes a bounded full match") do
        file = File.join(ENV.fetch('RTR_MAP_SOURCE'), "#{id}.dat")
        map = GameRoomDeathmatch::Maps::Map.new(RTRMapImporter.parse(File.binread(file), source_file: File.basename(file)))
        [2, 8].each { |count| match(map, count: count, limit: 24_000) }
      end
    end
  end

  run
end
