require_relative '../../../lib/deathmatch/engine'
require_relative '../../../lib/deathmatch/maps'

module RicochetEngineTest
  def self.assert(value, message)
    raise message unless value
  end

  def self.engine(map: nil, seed: 47, weapon: 0)
    game = GameRoomDeathmatch::Engine.new(player_count: 2, map: map, seed: seed)
    game.players.each { |player| player.shield_left = 0.0 }
    game.players[0].x, game.players[0].y, game.players[0].angle = 4.0, 4.0, 0.0
    game.players[1].x, game.players[1].y = 28.0, 20.0
    game.inventories[0].pickup(weapon)
    game.command(0, "weapon_select_#{weapon}") unless weapon.zero?
    game
  end

  def self.rico(game)
    game.snapshot['fx'].select { |row| row[1] == 'ricochet' }
  end

  def self.fire(game, point, offset: 0.0)
    before = game.players[0].ammo
    game.command(0, 'fire', aim_offset: offset)
    effects = rico(game)
    assert(effects.length == 1, "Expected one ricochet at #{point.inspect}, got #{effects.inspect}")
    row = effects.first
    distance = Math.hypot(row[3] - point[0], row[4] - point[1])
    assert(row[2] == 0 && distance <= 0.025, "Wrong shooter/impact: #{row.inspect}")
    assert((1..10).cover?(row[5]), 'Ricochet is not one of ten original variants')
    assert(game.players[0].ammo == before - 1, 'Ricochet changed ammunition use')
    assert(game.players[1].health == 100 && game.drain_kills.empty?, 'Ricochet damaged a player')
  end

  def self.grid(door: false, wall: false)
    tiles = Array.new(40 * 40, '1')
    tiles[4 * 40 + 8] = door ? '-1' : '0' if door || wall
    GameRoomDeathmatch::Maps::Map.new(id: 'rico', name: 'Rico', width: 40, height: 40,
      tile_runs: tiles.chunk(&:itself).map { |tile, run| [tile, run.length] },
      doors: [], loot_header: '0', ambient: [], entities: [], warnings: [])
  end

  fire(engine, [4.0, 24.0])
  game = engine
  game.players[0].x, game.players[0].y = 10.0, 4.0
  fire(game, [10.0, 7.0])
  fire(engine(map: grid(wall: true)), [4.0, 7.5])
  [false, true].each do |open|
    game = engine(map: grid(door: true))
    game.doors.enter(4, 8) if open
    fire(game, [4.0, 7.5])
  end
  game = engine
  game.players[0].angle = 90.0
  fire(game, [4.0, 0.0], offset: 90.0)
  puts 'PASS ricochet impact: border, legacy pillar, grid wall, closed/open blocking doors and shot aim offset'

  GameRoomDeathmatch::Weapons::DATA.each do |weapon|
    next if weapon.fire_mode == :melee || [13, 16].include?(weapon.id)
    game = engine(weapon: weapon.id)
    game.players[0].y, game.players[0].angle = 2.0, 180.0
    fire(game, [4.0, 0.0])
  end
  [4, 9].each do |id|
    game = engine(weapon: id)
    game.players[0].y, game.players[0].angle = 2.0, 180.0
    game.command(0, 'fire')
    game.step(GameRoomDeathmatch::Engine::MELEE_WINDUP)
    assert(rico(game).empty?, 'Melee generated a firearm ricochet')
  end
  puts 'PASS every firearm uses ricochets; fists and knife never do'

  [0.0, 1.0].each do |shield|
    game = engine
    game.players[1].x, game.players[1].y, game.players[1].shield_left = 4.0, 8.0, shield
    game.command(0, 'fire')
    assert(rico(game).empty?, 'Player hit continued to the wall')
    assert(game.players[1].health == (shield.zero? ? 93 : 100), 'Hit damage or shield handling changed')
  end
  game = engine(map: grid)
  game.command(0, 'fire')
  assert(rico(game).empty?, 'Range exhaustion invented an impact')
  game = engine
  game.players[0].ammo = 0
  game.command(0, 'fire')
  assert(rico(game).empty?, 'Empty weapon generated an impact')
  puts 'PASS no ricochet on player/shield hit, range exhaustion or empty weapon'

  first, second = engine, engine
  choices = []
  40.times do
    [first, second].each do |game|
      game.command(0, 'fire')
      game.step(0.16)
    end
    assert(first.snapshot == second.snapshot, 'Same shot data chose a different sound/state')
    choices << rico(first).last[5]
  end
  assert(first.players[0].ammo == 10, 'Ricochet changed fire cadence')
  50.times do |seed|
    game = engine(seed: seed)
    game.command(0, 'fire')
    choices << rico(game).last[5]
  end
  assert(choices.uniq.sort == (1..10).to_a, 'Deterministic selection lost part of the ten-file pool')
  puts 'PASS seeded shot choices cover all ten filenames without changing state or fire cadence'
end
