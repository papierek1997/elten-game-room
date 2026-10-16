require 'json'
engine_path = File.expand_path('../../../lib/deathmatch/engine.rb', __dir__)
require_relative '../../../lib/deathmatch/engine' if File.file?(engine_path)

module DeathmatchEngineTest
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
    puts "Deathmatch engine: #{@tests.length} tests, #{@assertions} assertions, #{failures} failures"
    exit 1 unless failures.zero?
  end

  test('new match has distinct healthy seats and durable scores') do
    assert(defined?(GameRoomDeathmatch::Engine), 'deathmatch engine is missing')
    engine = GameRoomDeathmatch::Engine.new(player_count: 2, scores: [4, 2], deaths: [2, 4], kill_sequence: 6)
    equal(2, engine.players.length, 'seat count')
    equal([4, 2], engine.players.map(&:kills), 'durable kills')
    equal([2, 4], engine.players.map(&:deaths), 'durable deaths')
    equal(6, engine.kill_sequence, 'durable sequence')
    equal([100, 100], engine.players.map(&:health), 'spawn health')
    equal([50, 50], engine.players.map(&:ammo), 'spawn ammunition')
    equal([1.5, 1.5], engine.players.map(&:shield_left), 'spawn protection')
    equal(2, engine.players.map { |p| [p.x, p.y] }.uniq.length, 'overlapping spawns')
  end
  test('movement uses facing, normalized diagonals and bounded turns') do
    engine = GameRoomDeathmatch::Engine.new(player_count: 2)
    player = engine.players[0]
    player.x = player.y = 4.0
    engine.step(1.0, inputs: {0 => {forward: 1}})
    near(4.0, player.x, 'north movement changed x')
    near(10.0, player.y, 'north movement speed')
    player.x = player.y = 4.0
    engine.step(1.0, inputs: {0 => {forward: 1, strafe: 1}})
    near(6.0, Math.hypot(player.x - 4.0, player.y - 4.0), 'diagonal accelerated')
    engine.step(0.5, inputs: {0 => {turn: 5}})
    near(60.0, player.angle, 'turn not clamped to 120 degrees per second')
    assert(engine.command(0, 'turn_right'), 'right snap rejected')
    near(150.0, player.angle, 'right snap angle')
    assert(engine.command(0, 'turn_left'), 'left snap rejected')
    near(60.0, player.angle, 'left snap angle')
    player.angle = 90.0
    player.x = player.y = 4.0
    engine.step(0.5, inputs: {0 => {forward: 5}})
    near(7.0, player.x, 'east movement or input clamping')
    near(4.0, player.y, 'east movement changed y')
  end
  test('walls and pillars stop movement without tunneling') do
    engine = GameRoomDeathmatch::Engine.new(player_count: 2)
    player = engine.players[0]
    player.x, player.y, player.angle = 8.0, 8.0, 90.0
    engine.step(1.0, inputs: {0 => {forward: 1}})
    assert(player.x < 9.0, 'movement tunneled through a pillar')
    assert(engine.walkable?(player.x, player.y), 'player overlaps a pillar')
    player.x, player.y, player.angle = 2.0, 2.0, 180.0
    engine.step(1.0, inputs: {0 => {forward: 1}})
    assert(player.y >= GameRoomDeathmatch::Engine::PLAYER_RADIUS, 'escaped southern wall')
    player.x, player.y, player.angle = 31.0, 23.0, 45.0
    engine.step(1.0, inputs: {0 => {forward: 1}})
    assert(player.x <= 32.0 - GameRoomDeathmatch::Engine::PLAYER_RADIUS, 'escaped eastern wall')
    assert(player.y <= 24.0 - GameRoomDeathmatch::Engine::PLAYER_RADIUS, 'escaped northern wall')
  end
  def self.place(engine, seat, x, y, angle = 0.0)
    player = engine.players[seat]
    player.x, player.y, player.angle = x, y, angle
    player.shield_left = 0.0
    player
  end

  def self.advance(engine, seconds, inputs = {})
    (seconds / 0.05).round.times { engine.step(0.05, inputs: inputs) }
  end

  test('every seat fires forgiving hitscan with damage and cooldown') do
    [0, 1].each do |seat|
      engine = GameRoomDeathmatch::Engine.new(player_count: 2)
      shooter = place(engine, seat, 4.0, 4.0)
      target = place(engine, 1 - seat, 4.65, 8.0)
      assert(engine.command(seat, 'fire'), 'first shot rejected')
      equal(93, target.health, 'aim assist missed target')
      equal(100, shooter.health, 'shooter damaged self')
      equal(49, shooter.ammo, 'shot did not consume one round')
      engine.step(0.159, inputs: {seat => {fire: true}})
      equal(93, target.health, 'cooldown allowed early shot')
      equal(49, shooter.ammo, 'cooldown consumed an early round')
      assert(engine.command(seat, 'fire'), 'a shot arriving just before the cooldown ended was not queued')
      equal(49, shooter.ammo, 'a queued shot fired before the cooldown ended')
      engine.step(0.001, inputs: {seat => {fire: true}})
      equal(86, target.health, 'cooldown never expired')
      equal(48, shooter.ammo, 'cooldown boundary did not fire exactly once')
      target.x = 5.0
      engine.step(0.16, inputs: {seat => {fire: true}})
      equal(86, target.health, 'shot hit outside forgiving radius')
      equal(47, shooter.ammo, 'out-of-radius test did not fire')
    end
  end
  test('hitscan stops at the first wall or player') do
    engine = GameRoomDeathmatch::Engine.new(player_count: 3)
    place(engine, 0, 8.0, 8.0, 90.0)
    target = place(engine, 1, 12.0, 8.0)
    place(engine, 2, 28.0, 20.0)
    engine.step(0.05, inputs: {0 => {fire: true}})
    equal(100, target.health, 'shot penetrated pillar')
    assert(!engine.line_clear?(8.0, 8.0, 12.0, 8.0), 'pillar invisible to line-of-sight')
    assert(engine.line_clear?(4.0, 4.0, 4.0, 20.0), 'open corridor blocked')
    assert(!engine.line_clear?(4.0, 4.0, 4.0, 25.0), 'ray escaped perimeter')
    place(engine, 0, 4.0, 4.0)
    place(engine, 1, 4.0, 8.0)
    behind = place(engine, 2, 4.0, 12.0)
    advance(engine, 0.3)
    assert(engine.command(0, 'fire'), 'open corridor shot rejected')
    equal(93, target.health, 'nearest target not hit')
    equal(100, behind.health, 'shot penetrated player')
  end
  test('kills respawn once and require fresh input after death') do
    engine = GameRoomDeathmatch::Engine.new(player_count: 2, scores: [4, 2], deaths: [2, 4], kill_sequence: 6)
    shooter = place(engine, 0, 4.0, 4.0)
    victim = place(engine, 1, 4.0, 8.0)
    14.times do |hit|
      assert(engine.command(0, 'fire'), 'rifle rejected a spaced kill shot')
      equal(100 - 7 * (hit + 1), victim.health, 'damage per hit changed')
      equal([], engine.drain_kills, 'fewer than fifteen hits caused a kill')
      engine.step(0.16)
    end
    equal(2, victim.health, 'fourteen hits did not leave two health')
    assert(engine.command(0, 'fire'), 'fifteenth hit rejected')
    equal(0, victim.health, 'fifteen hits were not lethal')
    equal(35, shooter.ammo, 'full-health kill did not require fifteen rounds')
    near(8.0, victim.respawn_left, 'respawn delay')
    equal(5, shooter.kills, 'kill count')
    equal(5, victim.deaths, 'death count')
    equal([{id: 7, killer: 0, victim: 1}], engine.drain_kills, 'durable kill record')
    equal([], engine.drain_kills, 'kill record drained twice')
    assert(!engine.command(1, 'turn_right'), 'dead player accepted command')
    held = {1 => {forward: 1, turn: 1, fire: true}}
    position = [victim.x, victim.y, victim.angle, victim.ammo]
    advance(engine, 7.95, held)
    equal(position, [victim.x, victim.y, victim.angle, victim.ammo], 'dead player acted')
    equal(0, victim.health, 'early respawn')
    engine.step(0.05, inputs: held)
    equal(100, victim.health, 'respawn did not restore health')
    equal(-1, victim.ammo, 'respawn did not select unlimited-ammo Fists')
    equal(4, engine.weapon(1).id, 'respawn did not select Fists')
    near(1.5, victim.shield_left, 'respawn protection')
    equal([30.0, 22.0], [victim.x, victim.y], 'respawn was not farthest from opponent')
    position = [victim.x, victim.y, victim.angle, victim.ammo]
    engine.step(0.05, inputs: held)
    equal(position, [victim.x, victim.y, victim.angle, victim.ammo], 'held death input replayed at spawn')
    engine.step(0.05)
    engine.step(0.05, inputs: {1 => {forward: 1}})
    assert([victim.x, victim.y] != position.first(2), 'fresh respawn input blocked')
    equal(7, engine.kill_sequence, 'sequence advanced without a kill')
  end

  test('protected and dead players cannot take damage') do
    engine = GameRoomDeathmatch::Engine.new(player_count: 2)
    place(engine, 0, 4.0, 4.0)
    target = place(engine, 1, 4.0, 8.0)
    target.shield_left = 1.5
    engine.step(1.0)
    engine.step(0.499)
    assert(engine.command(0, 'fire'), 'protected-target probe did not fire')
    equal(100, target.health, 'protected player took damage')
    engine.step(0.001)
    near(0.0, target.shield_left, 'protection did not expire at 1.5 seconds')
    engine.step(0.159)
    assert(engine.command(0, 'fire'), 'unprotected-target probe did not fire')
    equal(93, target.health, 'protection never expired')
    14.times do
      engine.step(0.16)
      assert(engine.command(0, 'fire'), 'follow-up kill shot rejected')
    end
    equal(0, target.health, 'target not killed after fifteen unprotected hits')
    advance(engine, 0.6, {0 => {fire: true}})
    equal(0, target.health, 'corpse took damage')
    equal(1, engine.drain_kills.length, 'corpse generated extra kills')
  end
  test('empty magazines reload only after the full delay and consume finite reserve') do
    engine = GameRoomDeathmatch::Engine.new(player_count: 2)
    shooter = place(engine, 0, 4.0, 4.0, 180.0)
    assert(!engine.command(0, 'reload'), 'full magazine started reload')
    engine.inventories[0].clips = 2
    3.times do
      engine.inventories[0].pickup(0) if engine.inventories[0].clips == 1
      clips = engine.inventories[0].clips
      advance(engine, 7.8, {0 => {fire: true}})
      equal(1, shooter.ammo, 'magazine did not retain its fiftieth round')
      advance(engine, 0.2, {0 => {fire: true}})
      equal(0, shooter.ammo, 'magazine was not exhausted or went negative')
      advance(engine, 0.2, {0 => {fire: true}})
      equal(0, shooter.ammo, 'empty firing made ammunition negative')
      assert(engine.command(0, 'reload'), 'empty reload rejected')
      equal(clips - 1, engine.inventories[0].clips, 'reload failed to consume one finite clip')
      near(3.216, shooter.reload_left, 'reload duration')
      assert(!engine.command(0, 'reload'), 'duplicate reload restarted timer')
      advance(engine, 3.2, {0 => {fire: true}})
      engine.step(0.015, inputs: {0 => {fire: true}})
      equal(0, shooter.ammo, 'reload completed early or fired during reload')
      assert(shooter.reload_left > 0, 'reload timer ended early')
      engine.step(0.001)
      equal(50, shooter.ammo, 'reload did not restore full magazine at 3.216 seconds')
      near(0.0, shooter.reload_left, 'reload timer not cleared')
    end
    advance(engine, 8.2, {0 => {fire: true}})
    equal(0, shooter.ammo, 'last finite magazine was not exhausted')
    assert(!engine.command(0, 'reload'), 'reload invented a clip after finite reserves ran out')
    near(0.0, shooter.reload_left, 'rejected dry reload started a timer')
  end
  test('joining appends a safe seat without changing existing combat state') do
    engine = GameRoomDeathmatch::Engine.new(player_count: 2, scores: [3, 1], deaths: [1, 3], kill_sequence: 4)
    player = place(engine, 0, 4.0, 4.0, 180.0)
    engine.step(0.05, inputs: {0 => {fire: true}})
    engine.command(0, 'reload')
    old_players = engine.players.dup
    old_state = old_players.map(&:to_a)
    equal(2, engine.add_player, 'join did not return appended seat')
    equal(old_state, engine.players.first(2).map(&:to_a), 'join reset current players')
    assert(old_players.each_with_index.all? { |p, i| p.equal?(engine.players[i]) }, 'join replaced seats')
    equal(4, engine.kill_sequence, 'join reset kill sequence')
    newcomer = engine.players[2]
    distances = GameRoomDeathmatch::Engine::SPAWNS.map do |x, y|
      old_players.map { |p| Math.hypot(x - p.x, y - p.y) }.min
    end
    near(distances.max, old_players.map { |p| Math.hypot(newcomer.x - p.x, newcomer.y - p.y) }.min, 'join did not choose safest spawn')
    equal([100, 50, 1.5, 0, 0], [newcomer.health, newcomer.ammo, newcomer.shield_left, newcomer.kills, newcomer.deaths], 'newcomer combat state')
    5.times { |i| equal(i + 3, engine.add_player, 'seat index shifted') }
    equal(nil, engine.add_player, 'ninth player accepted')
    equal(8, engine.players.length, 'maximum players')
    assert(engine.players.all? { |p| engine.walkable?(p.x, p.y) }, 'join spawned in a wall')
    equal(8, engine.players.map { |p| [p.x, p.y] }.uniq.length, 'join overlapped a player')
  end
  test('snapshots carry precise detached geometry and bounded ordered audio effects') do
    engine = GameRoomDeathmatch::Engine.new(player_count: 2)
    initial = engine.snapshot
    equal(%w[fx k p], initial.keys.sort, 'snapshot schema')
    equal(2, initial['p'].length, 'snapshot player rows')
    equal(15, initial['p'][0].length, 'snapshot player columns')
    equal([0, 4, (1 << 0) | (1 << 4) | (1 << 9)], initial['p'][0].last(3), 'snapshot default loadout')
    equal(2, initial['fx'].count { |effect| effect[1] == 'spawn' }, 'initial spawn audio')
    observed = initial['fx'].map { |effect| effect[1] }
    shooter = place(engine, 0, 4.123456, 4.0, 0.123456)
    equal([4.123456, 4.0, 0.123456], engine.snapshot['p'][0].first(3), 'local snapshot coordinate precision')
    advance(engine, 0.5, {0 => {forward: 1}})
    observed.concat(engine.snapshot['fx'].map { |effect| effect[1] })
    place(engine, 0, 8.0, 8.0, 90.0)
    advance(engine, 0.5, {0 => {forward: 1}})
    observed.concat(engine.snapshot['fx'].map { |effect| effect[1] })
    place(engine, 0, 4.0, 4.0)
    place(engine, 1, 4.0, 8.0).health = 7
    engine.step(0.05, inputs: {0 => {fire: true}})
    engine.command(0, 'reload')
    observed.concat(engine.snapshot['fx'].map { |effect| effect[1] })
    advance(engine, 3.2)
    engine.step(0.016)
    shooter.ammo = 0
    engine.step(0.05, inputs: {0 => {fire: true}})
    observed.concat(engine.snapshot['fx'].map { |effect| effect[1] })
    advance(engine, 2.0)
    observed.concat(engine.snapshot['fx'].map { |effect| effect[1] })
    %w[step shot hit death spawn reload empty bump].each do |kind|
      assert(observed.include?(kind), "missing #{kind} audio effect")
    end
    advance(engine, 20.0, {0 => {forward: 1, fire: true}})
    snapshot = engine.snapshot
    assert(snapshot['fx'].length <= 12, 'audio effects grew without bound')
    ids = snapshot['fx'].map(&:first)
    equal(ids.sort.uniq, ids, 'audio serials repeated or out of order')
    assert(ids.first > initial['fx'].last[0], 'old effects were never evicted')
    assert(snapshot['fx'].all? { |effect| effect.length == 6 }, 'audio effect schema')
    equal(engine.kill_sequence, snapshot['k'], 'snapshot kill sequence')
    JSON.generate(snapshot)
    snapshot['p'][0][0] = -999
    snapshot['fx'][0][3] = -999
    assert(engine.snapshot['p'][0][0] >= 0, 'snapshot mutated players')
    assert(engine.snapshot['fx'][0][3] >= 0, 'snapshot mutated effects')
  end
  test('invalid external values cannot poison or advance the simulation') do
    engine = GameRoomDeathmatch::Engine.new(player_count: 2)
    original = engine.snapshot
    [0, -1, Float::NAN, Float::INFINITY, nil, 'bad', {}].each do |dt|
      engine.step(dt, inputs: {0 => {forward: 1, fire: true}})
      equal(original, engine.snapshot, 'invalid dt changed simulation')
    end
    [-1, 2, 100, nil, '0', Float::NAN].each do |seat|
      assert(!engine.command(seat, 'turn_right'), 'invalid seat controlled a player')
    end
    assert(!engine.command(0, 'unknown'), 'unknown command accepted')
    player = place(engine, 0, 4.0, 4.0)
    engine.step(0.05, inputs: {0 => {forward: Float::NAN, strafe: Float::INFINITY, turn: {}, fire: 'yes'}})
    equal([4.0, 4.0, 0.0, 50], [player.x, player.y, player.angle, player.ammo], 'invalid controls were applied')
    [nil, [], true, {0 => true}].each { |input| engine.step(0.05, inputs: input) }
    equal([4.0, 4.0, 0.0, 50], [player.x, player.y, player.angle, player.ammo], 'malformed input moved player')
    engine.step(1000, inputs: {0 => {forward: 1}})
    near(10.0, player.y, 'dt was not capped at one second')
    JSON.generate(engine.snapshot)
    equal(8, GameRoomDeathmatch::Engine.new(player_count: 99).players.length, 'initial roster exceeded cap')
    [nil, Float::NAN, -4, 'bad'].each do |count|
      equal(2, GameRoomDeathmatch::Engine.new(player_count: count).players.length, 'invalid roster size')
    end
    invalid = GameRoomDeathmatch::Engine.new(player_count: 2, scores: [Float::NAN, -5], deaths: [Float::INFINITY], kill_sequence: Float::NAN)
    equal([0, 0], invalid.players.map(&:kills), 'invalid durable kills')
    equal([0, 0], invalid.players.map(&:deaths), 'invalid durable deaths')
    equal(0, invalid.kill_sequence, 'invalid durable sequence')
  end

  test('large steps preserve timed fire cadence through fixed substeps') do
    coarse = GameRoomDeathmatch::Engine.new(player_count: 2)
    fine = GameRoomDeathmatch::Engine.new(player_count: 2)
    [coarse, fine].each { |engine| place(engine, 0, 4.0, 4.0, 180.0) }
    coarse.step(1.0, inputs: {0 => {fire: true}})
    advance(fine, 1.0, {0 => {fire: true}})
    equal(43, coarse.players[0].ammo, 'large step lost held shots')
    equal(fine.snapshot, coarse.snapshot, 'coarse and fine step snapshots diverged')
  end
  test('bot aims through ordinary input and reloads through the engine command') do
    bot_path = File.expand_path('../../../lib/deathmatch/bot.rb', __dir__)
    require_relative '../../../lib/deathmatch/bot' if File.file?(bot_path)
    assert(defined?(GameRoomDeathmatch::Bot), 'deathmatch bot is missing')
    engine = GameRoomDeathmatch::Engine.new(player_count: 2)
    player = place(engine, 0, 4.0, 4.0)
    victim = place(engine, 1, 4.0, 8.0)
    bot = GameRoomDeathmatch::Bot.new(0)
    input = bot.input(engine, 0.05)
    equal(true, input[:fire], 'aligned bot did not fire')
    equal(100, victim.health, 'bot directly applied damage')
    engine.step(0.05, inputs: {0 => input})
    equal(93, victim.health, 'bot input did not use ordinary firing')
    player.ammo = 0
    bot.input(engine, 0.05)
    near(3.216, player.reload_left, 'bot did not request normal reload')
    place(engine, 0, 8.0, 8.0, 90.0)
    place(engine, 1, 12.0, 8.0)
    equal(false, bot.input(engine, 0.05)[:fire], 'bot targeted through a pillar')
    equal({}, GameRoomDeathmatch::Bot.new(-1).input(engine, 0.05), 'invalid bot seat controlled a player')
    equal({}, bot.input(engine, Float::NAN), 'invalid bot dt produced controls')
  end
  def self.bot_match(count)
    engine = GameRoomDeathmatch::Engine.new(player_count: count)
    bots = count.times.map { |seat| GameRoomDeathmatch::Bot.new(seat) }
    kills = []
    ticks = 0
    6000.times do |tick|
      inputs = bots.each_with_index.to_h { |bot, seat| [seat, bot.input(engine, 0.05)] }
      engine.step(0.05, inputs: inputs)
      kills.concat(engine.drain_kills)
      assert(engine.players.each_with_index.all? do |p, seat|
        weapon = engine.weapon(seat)
        ammo_valid = weapon.fire_mode == :melee ? p.ammo == -1 : p.ammo.between?(0, weapon.magazine_size)
        engine.walkable?(p.x, p.y) && p.health.between?(0, 100) && ammo_valid
      end, 'bot match escaped combat bounds')
      ticks = tick + 1
      break if engine.players.any? { |player| player.kills >= 10 }
    end
    assert(engine.players.any? { |player| player.kills >= 10 }, "#{count}-bot match stalled: #{engine.players.map(&:kills).inspect}")
    equal(kills.length, engine.players.sum(&:kills), 'bot kills did not match drained events')
    equal(kills.length, engine.players.sum(&:deaths), 'bot deaths did not match kills')
    equal((1..kills.length).to_a, kills.map { |kill| kill[:id] }, 'bot kill IDs have gaps or duplicates')
    assert(kills.length >= 10, 'bot simulation was vacuous')
    puts "BOT MATCH #{count} seats: #{ticks} ticks, kills=#{engine.players.map(&:kills).inspect}, events=#{kills.length}"
    [engine.snapshot, kills, ticks]
  end

  test('bots finish deterministic full matches from real spawns') do
    first = bot_match(2)
    equal(first, bot_match(2), 'same bot match was not deterministic')
    bot_match(8)
  end
end

DeathmatchEngineTest.run
