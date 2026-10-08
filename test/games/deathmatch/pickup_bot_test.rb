require_relative '../../../lib/deathmatch/bot'
require_relative '../../../lib/deathmatch/maps'

module DeathmatchPickupBotTest
  @tests = []
  @assertions = 0

  def self.assert(value, message)
    @assertions += 1
    raise message unless value
  end

  def self.test(name, &block); @tests << [name, block]; end

  def self.empty_rifle(engine)
    engine.inventories[0].clips = 2
    engine.aim(0, 180)
    9.times { engine.step(1, inputs: {0 => {fire: true}}) }
    assert(engine.players[0].ammo.zero?, 'fixture did not empty the first MK-14 magazine')
    assert(engine.command(0, 'reload'), 'fixture could not reload its finite reserve')
    4.times { engine.step(1) }
    9.times { engine.step(1, inputs: {0 => {fire: true}}) }
    assert(engine.players[0].ammo.zero? && !engine.inventories[0].can_reload?, 'fixture did not exhaust the finite reserve')
  end

  test('exhausted rifle switches to a picked-up firearm without inventing ammunition') do
    engine = GameRoomDeathmatch::Engine.new(player_count: 2)
    empty_rifle(engine)
    engine.inventories[0].pickup(10)
    before = engine.inventories[0].owned_mask
    bot = GameRoomDeathmatch::Bot.new(0)
    20.times { engine.step(0.05, inputs: {0 => bot.input(engine, 0.05)}) }
    assert(engine.weapon(0).id == 10, 'bot stopped at melee instead of selecting its picked-up M16')
    assert(engine.inventories[0].owned_mask == before, 'bot invented an unowned weapon')
  end

  GameRoomDeathmatch::Weapons::DATA.each do |weapon|
    test("#{weapon.name} repeats ordinary #{weapon.fire_mode} attacks and closes to its range") do
      engine = GameRoomDeathmatch::Engine.new(player_count: 2)
      engine.inventories[0].pickup(weapon.id)
      13.times do
        break if engine.weapon(0).id == weapon.id
        engine.command(0, 'weapon_next')
      end
      shooter, victim = engine.players
      shooter.x, shooter.y, shooter.angle, shooter.shield_left = 4.0, 4.0, 0.0, 0.0
      victim.x, victim.y, victim.health, victim.shield_left = 4.0, 10.0, 10_000, 0.0
      bot = GameRoomDeathmatch::Bot.new(0)
      fire = []
      (weapon.id == 13 ? 480 : 160).times do
        before = engine.players.map { |p| [p.x, p.y, p.angle, p.health, p.kills, p.deaths] }
        input = bot.input(engine, 0.025)
        assert(before == engine.players.map { |p| [p.x, p.y, p.angle, p.health, p.kills, p.deaths] }, 'bot directly changed combat state')
        fire << input[:fire]
        engine.step(0.025, inputs: {0 => input})
      end
      assert(10_000 - victim.health >= 2 * weapon.damage, "#{weapon.name} failed to strike repeatedly: damage=#{10_000 - victim.health}")
      if weapon.fire_mode == :auto
        assert(fire.each_cons(5).any? { |held| held.all? }, 'automatic weapon was unnecessarily pulsed')
      else
        assert(fire.include?(false) && fire.include?(true), 'nonautomatic weapon never released and rearmed')
      end
      if weapon.fire_mode == :melee
        assert(shooter.ammo == -1, 'melee consumed its unlimited-ammo sentinel')
        assert(Math.hypot(shooter.x - victim.x, shooter.y - victim.y) < weapon.range, 'melee bot stopped outside reach')
      end
    end
  end

  test('exhausted default loadout falls back to melee and still earns ordinary kills') do
    engine = GameRoomDeathmatch::Engine.new(player_count: 2)
    empty_rifle(engine)
    shooter, victim = engine.players
    shooter.x, shooter.y, shooter.angle = 4.0, 4.0, 0.0
    victim.x, victim.y = 4.0, 10.0
    bot = GameRoomDeathmatch::Bot.new(0)
    200.times do
      engine.step(0.025, inputs: {0 => bot.input(engine, 0.025)})
      break if engine.kill_sequence > 0
    end
    assert(engine.weapon(0).fire_mode == :melee, 'dry default inventory never selected melee')
    assert(engine.drain_kills == [{id: 1, killer: 0, victim: 1}], 'dry bot stalled instead of earning an ordinary melee kill')
  end

  test('an actual present acquired while using melee makes a found firearm usable') do
    map = GameRoomDeathmatch::Maps.fetch('rtr_squaremap')
    engine = GameRoomDeathmatch::Engine.new(player_count: 2, map: map)
    empty_rifle(engine)
    bot = GameRoomDeathmatch::Bot.new(0)
    engine.step(0.01, inputs: {0 => bot.input(engine, 0.01)})
    assert(engine.weapon(0).fire_mode == :melee, 'fixture did not reach finite-ammo fallback')
    player = engine.players[0]
    assert(!engine.presents.drop(player.x, player.y, 10).nil?, 'fixture could not place a real dropped weapon')
    engine.step(0.01)
    assert(engine.snapshot['fx'].any? { |fx| fx[1] == 'weapon_take' && fx[2] == 0 && fx[5] == 10 }, 'ordinary engine pickup did not acquire the firearm')
    bot.input(engine, 0.01)
    assert(engine.weapon(0).id == 10 && player.ammo == 150, 'melee bot ignored its newly collected M16')
  end

  failures = 0
  @tests.each do |name, block|
    begin
      block.call
      puts "PASS #{name}"
    rescue StandardError => error
      failures += 1
      warn "FAIL #{name}: #{error.class}: #{error.message}\n#{error.backtrace.first(3).join("\n")}"
    end
  end
  puts "Deathmatch pickup bot: #{@assertions} assertions, #{failures} failures"
  exit 1 unless failures.zero?
end
