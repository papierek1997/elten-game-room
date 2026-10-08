require 'json'
require 'digest'
require_relative '../../lib/deathmatch/maps'
require_relative '../../lib/deathmatch/bot'

module DeathmatchMapAudit
  module_function

  def clock
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def components(map)
    width, height = map.width.to_i, map.height.to_i
    legacy = map.id == 'arena'
    cells = Array.new(width * height) do |index|
      x, y = index.divmod(height)
      legacy ? map.walkable?(x + 0.5, y + 0.5) : !map.solid_cell?(x, y)
    end
    result = []
    cells.each_index do |start|
      next unless cells[start]
      queue, cursor = [start], 0
      cells[start] = false
      while cursor < queue.length
        index = queue[cursor]
        cursor += 1
        x, y = index.divmod(height)
        neighbours = []
        neighbours << index - height if x > 0
        neighbours << index + height if x < width - 1
        neighbours << index - 1 if y > 0
        neighbours << index + 1 if y < height - 1
        neighbours.each do |other|
          next unless cells[other]
          cells[other] = false
          queue << other
        end
      end
      result << queue
    end
    result.sort_by { |group| -group.length }
  end

  def geometry(map)
    started = clock
    map.walls
    spawns = map.spawns
    load_ms = (clock - started) * 1000
    groups = components(map)
    main = groups.first.to_h { |index| [index, true] }
    reachable = ->(x, y) { main[x.to_i * map.height.to_i + y.to_i] == true }
    doors = GameRoomDeathmatch::Doors.new(map)
    door_checks = doors.definitions.each_with_index.map do |door, index|
      x, y = door.values_at(:x, :y)
      sides = [[1, 0], [0, 1]].any? do |dx, dy|
        [-1, 0, 1].all? { |n| map.walkable?(x + dx * n, y + dy * n) }
      end
      doors.enter(x, y)
      opened = doors.open?(index)
      doors.advance(2.0)
      door.merge(two_sides: sides, reachable: reachable.call(x, y), cycle: opened && !doors.open?(index))
    end
    pool = GameRoomDeathmatch::Presents.new(map).send(:cells) unless GameRoomDeathmatch::Presents.count(map).zero?
    entities = map.entities.map do |entity|
      entity.slice(:category, :label, :x, :y, :line).merge(
        floor: map.walkable?(entity[:x], entity[:y]), reachable: reachable.call(entity[:x], entity[:y]))
    end
    {
      id: map.id, name: map.name, dimensions: [map.width, map.height], load_ms: load_ms,
      source_sha256: map.data[:source_sha256],
      geometry_sha256: Digest::SHA256.hexdigest(JSON.generate(map.data.values_at(:width, :height, :tile_runs))),
      content_sha256: Digest::SHA256.hexdigest(JSON.generate(map.data.values_at(:header, :tile_runs, :entity_lines))),
      warnings: map.warnings, components: groups.map(&:length), walkable_cells: groups.sum(&:length),
      pocket_samples: groups.drop(1).map { |group| group.first(10).map { |index| index.divmod(map.height.to_i) } },
      spawns: spawns, valid_spawns: spawns.uniq.length == 8 && spawns.all? { |x, y| map.walkable?(x, y) && reachable.call(x, y) },
      spawn_on_door: spawns.any? { |x, y| doors.definitions.any? { |d| d[:x] == x && d[:y] == y } },
      loot: GameRoomDeathmatch::Presents.count(map), loot_cells: pool&.length || 0,
      unreachable_loot_cells: pool&.reject { |x, y| reachable.call(x, y) } || [],
      doors: door_checks, entities: entities, ambient: map.ambient
    }
  end

  def smoke(map, count, ticks: 640)
    engine = GameRoomDeathmatch::Engine.new(player_count: count, map: map, seed: 1212)
    bots = count.times.map { |seat| GameRoomDeathmatch::Bot.new(seat) }
    movement = Array.new(count, 0.0)
    timings = []
    ticks.times do
      before = engine.players.map { |player| [player.x, player.y] }
      start = clock
      inputs = bots.each_with_index.to_h { |bot, seat| [seat, bot.input(engine, 0.05)] }
      engine.step(0.05, inputs: inputs)
      timings << (clock - start) * 1000
      engine.players.each_with_index do |player, seat|
        raise "#{map.id}: player #{seat} escaped map" unless map.walkable?(player.x, player.y)
        movement[seat] += Math.hypot(player.x - before[seat][0], player.y - before[seat][1])
      end
    end
    raise "#{map.id}: stationary bot" unless movement.all? { |distance| distance > 0.5 }
    pickup = nil
    unless engine.presents.slots.empty?
      item = engine.presents.slots.find(&:active)
      unless item
        engine.presents.advance(31.0)
        item = engine.presents.slots.find(&:active)
      end
      player = engine.players.first
      player.x, player.y, player.health = item.x, item.y, 100
      pickup = !engine.presents.collect(engine.players).empty?
      raise "#{map.id}: pickup failed" unless pickup
    end
    {players: count, ticks: ticks, simulated_seconds: ticks * 0.05, movement: movement,
      first_frame_ms: timings.first, max_frame_ms: timings.max,
      p95_frame_ms: timings.sort.fetch((timings.length * 0.95).floor), pickup: pickup,
      kills: engine.players.map(&:kills)}
  end
end
