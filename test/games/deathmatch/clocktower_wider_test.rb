require_relative '../../support/assertions'
require_relative '../../support/deathmatch_map_audit'
require_relative '../../support/deathmatch_audio'
require_relative '../../../lib/deathmatch/audio'
require_relative '../../../lib/deathmatch/echo_geometry'
require_relative '../../../tools/generate-clocktower-wider'

include GameRoomTest::Assertions

generator = ClocktowerWiderGenerator
original = GameRoomDeathmatch::Maps.fetch('rtr_clocktower')
wider = GameRoomDeathmatch::Maps.fetch('rtr_clocktower_wider')
original_bytes = Marshal.dump(original.data)
record, columns, rows = generator.generate
assert_equal([2, 6], columns)
assert_equal([154, 198], rows)
assert_equal([[4, 172], [4, 173], [4, 174], [4, 175], [4, 176], [6, 156]], record[:generation][:widened_connectors])
assert_equal([203, 203], [wider.width, wider.height])
assert_equal('clocktower wider', wider.name)
assert_equal(record, wider.data, 'Committed map differs from generated data')
assert_equal(record, generator.generate.first, 'Generator is not deterministic')
assert_equal(original_bytes, Marshal.dump(original.data), 'Generator mutated the original')
assert_equal('87ac2635e2ebc95883eb08d4888cddcaf7c67258ffa6ec3f8ba2ac066fac9606',
  Digest::SHA256.hexdigest(RTRMapImporter.rebuild(original.data)), 'Original Clocktower bytes changed')
assert_equal(record[:source_sha256], Digest::SHA256.hexdigest(RTRMapImporter.rebuild(record)))
assert_equal(File.binread(File.expand_path('../../../lib/deathmatch/clocktower_wider_data.rb', __dir__)), generator.render(record).b)
assert_equal(original.data[:source_sha256], record[:generation][:source_sha256])
assert_equal([], wider.warnings)
assert_equal(original.data[:loot_header], record[:loot_header])
assert_equal(original.entities.length, wider.entities.length)
assert_equal(original.ambient.length, wider.ambient.length)
[:entities, :ambient, :doors].each do |key|
  original.data[key].zip(record[key]).each do |before, after|
    expected = before.reject { |field, _| [:x, :y, :raw, :line].include?(field) }
    expected.merge!(x: generator.remap(before[:x], columns), y: generator.remap(before[:y], rows))
    assert_equal(expected, after.reject { |field, _| [:raw, :line].include?(field) }, "#{key} changed beyond coordinate remapping")
  end
end
ids = GameRoomDeathmatch::Maps.selectable.map(&:id)
assert_equal('rtr_clocktower_wider', ids.fetch(ids.index('rtr_clocktower') + 1))
assert_equal({min_players: 2, max_players: 6}, GameRoomDeathmatch::Maps.recommendation(wider.id))
puts 'PASS deterministic generated record, source SHA-256, immutable original, recommendation and menu order'

original.width.times do |x|
  original.height.times do |y|
    nx, ny = generator.remap(x, columns), generator.remap(y, rows)
    if record[:generation][:widened_connectors].include?([nx, ny])
      assert_equal('0', original.tile_at(x, y), 'Elbow correction overwrote an original non-wall')
      next
    end
    assert_equal(original.tile_at(x, y), wider.tile_at(nx, ny), "Original material changed at #{x},#{y}")
  end
end

raw = RTRMapImporter.rebuild(original.data) + "1\nloot\n2\n140\n4\nclock\n6\n170\n6\n160\n3\nadoor\n"
fixture = RTRMapImporter.parse(raw, source_file: 'clocktower.dat')
mapped, = generator.generate(fixture)
assert_equal([[1, 'loot', 2, 140], [4, 'clock', 7, 171], [6, 'adoor', 4, 161]],
  mapped[:entities].last(3).map { |entity| entity.values_at(:category, :label, :x, :y) })
assert_equal([7, 171, 'deathmatch_ambient_clock'], mapped[:ambient].last.values_at(:x, :y, :asset))
assert_equal([4, 161, 'adoor'], mapped[:doors].first.values_at(:x, :y, :label))
puts 'PASS tile materials, loot metadata, and all entity/ambient/door coordinate formats remap consistently'

run_width = lambda do |map, x, y, axis|
  dx, dy = axis.zero? ? [1, 0] : [0, 1]
  1 + [-1, 1].sum do |sign|
    distance = 1
    distance += 1 until map.solid_cell?(x + dx * distance * sign, y + dy * distance * sign)
    distance - 1
  end
end
histograms = [original, wider].map do |map|
  histogram = Hash.new(0)
  including_doors = Hash.new(0)
  map.width.times do |x|
    map.height.times do |y|
      next unless map.surface_at(x, y)
      width = [0, 1].map { |axis| run_width.call(map, x, y, axis) }.min
      histogram[width] += 1 if map.surface_at(x, y) > 0
      including_doors[width] += 1
    end
  end
  assert_equal(histogram, generator.histogram(map), 'Generator histogram differs from independent cell scan')
  assert_equal(including_doors, generator.histogram(map, include_doors: true), 'Inclusive histogram differs from independent cell scan')
  puts "HISTOGRAM #{map.id} floor excluding doors: #{histogram.sort.to_h}"
  puts "HISTOGRAM #{map.id} including open doors: #{including_doors.sort.to_h}"
  histogram
end
assert_equal(72, histograms[0][2])
assert_equal(552, histograms[0][4])
assert_equal(0, histograms[1][1])
assert_equal(0, histograms[1][2], 'Widened floor retains a two-cell throat')
assert_equal(2097, histograms[1].values.sum)
[0, 1].each do |axis|
  generator.passages(original, axis).each do |first, last, cross|
    x, y = axis.zero? ? [first, cross] : [cross, first]
    width = run_width.call(wider, generator.remap(x, columns), generator.remap(y, rows), axis)
    expected = first == last ? 3 : last - first + 2
    expected = 4 if [axis, first, last, cross] == [0, 6, 7, 155]
    assert_equal(expected, width, "Passage #{[axis, first, last, cross]} did not gain exactly one cell")
  end
end
puts 'PASS ordinary passages widen by one cell; one-cell elbows become three, with one crossing extended by two'

source_doors, doors = [original, wider].map { |map| GameRoomDeathmatch::Doors.new(map) }
[11, 22, 31, 42, 53, 64, 77, 98, 119, 131].each do |y|
  assert(wider.walkable?(3, y), "Widened west corridor has a pillar at the doorway centre 3,#{y}")
  assert_equal(%w[-1 -1 -1], (2..4).map { |x| wider.tile_at(x, y) }, 'Widened doorway contains a wall or floor gap')
end
assert_equal(35, doors.definitions.length)
source_doors.definitions.each do |door|
  expected = door.merge(x: generator.remap(door[:x], columns), y: generator.remap(door[:y], rows))
  assert(doors.definitions.include?(expected), 'Original door was lost or incorrectly remapped')
end
door_groups = lambda do |definitions|
  remaining = definitions.map { |door| door.values_at(:x, :y) }
  groups = []
  until remaining.empty?
    group, cursor = [remaining.shift], 0
    while cursor < group.length
      x, y = group[cursor]
      [[x - 1, y], [x + 1, y], [x, y - 1], [x, y + 1]].each do |cell|
        group << cell if remaining.delete(cell)
      end
      cursor += 1
    end
    groups << group.sort
  end
  groups
end
source_groups, groups = [source_doors, doors].map { |model| door_groups.call(model.definitions) }
assert_equal(13, source_groups.length)
assert_equal(source_groups.length, groups.length, 'A doorway was split, merged or invented')
matched_groups = source_groups.map do |group|
  mapped = group.map { |x, y| [generator.remap(x, columns), generator.remap(y, rows)] }
  matches = groups.select { |candidate| (mapped - candidate).empty? }
  assert_equal(1, matches.length, "Remapped doorway is disconnected: #{group}")
  target = matches.first
  [0, 1].each do |axis|
    low, high = group.map { |cell| cell[axis] }.minmax
    first, last = target.map { |cell| cell[axis] }.minmax
    assert(last - first >= high - low, "Doorway narrowed: #{group}")
  end
  xs, ys = target.transpose.map(&:minmax)
  rectangle = (xs.first..xs.last).to_a.product((ys.first..ys.last).to_a)
  assert_equal(rectangle.sort, target, "Wall or floor gap inside doorway: #{group}")
  assert_equal(mapped, target, 'Single-cell door was duplicated') if group.length == 1
  target
end
assert_equal(groups.sort, matched_groups.sort, 'Door groups do not map one-to-one')
puts 'PASS all 13 door groups remain connected, never narrower, with no gaps and no duplicated single-cell door'

[[%w[0 -1 0], 1, %w[0 -1 0 0]], [%w[0 -1 15], 1, %w[0 -1 15 15]],
 [%w[0 -1 -1 0], 1, %w[0 -1 -1 -1 0]], [%w[0 -1 -1 0], 2, %w[0 -1 -1 -1 0]]].each do |tokens, duplicate, expected|
  [0, 1].each do |axis|
    grid = axis.zero? ? tokens.map { |token| ['0', token, '0'] } : [Array.new(tokens.length, '0'), tokens, Array.new(tokens.length, '0')]
    before = Marshal.dump(grid)
    expanded = axis.zero? ? generator.expand(grid, [duplicate]) : generator.expand(grid.transpose, [duplicate]).transpose
    actual = axis.zero? ? expanded.map { |line| line[1] } : expanded[1]
    assert_equal(expected, actual, "Door duplication failed on axis #{axis}")
    assert_equal(before, Marshal.dump(grid), 'Door expansion mutated its source')
  end
end
puts 'PASS row and column copies preserve multi-cell openings and single-cell doors, without mutating the source'

geometry = DeathmatchMapAudit.geometry(wider)
assert_equal([2132], geometry[:components])
assert(geometry[:valid_spawns] && !geometry[:spawn_on_door], 'Unsafe or unreachable spawns')
assert_equal([], geometry[:unreachable_loot_cells])
assert(geometry[:doors].all? { |door| door[:cycle] && door[:reachable] && door[:two_sides] }, 'Broken doorway')

doors.definitions.each do |door|
  x, y = door.values_at(:x, :y)
  [[1, 0], [0, 1]].each do |dx, dy|
    next unless [-1, 1].all? { |sign| wider.walkable?(x + dx * sign, y + dy * sign) }
    assert(doors.ray_distance(x - dx, y - dy, dx, dy) < 1.0, 'Closed door does not block its ray')
  end
end

audio = GameRoomDeathmatch::Audio.new(RadarProgramProbe.new)
audio.map = wider
labels = audio.instance_variable_get(:@door_labels)
assert_equal(GameRoomDeathmatch::WorldAudio::DOOR_VARIANTS.sort, labels.uniq.sort)
assert_equal(35, labels.length)
source_audio = GameRoomDeathmatch::Audio.new(RadarProgramProbe.new)
source_audio.map = original
source_labels = source_audio.instance_variable_get(:@door_labels)
source_groups.zip(matched_groups).each do |before, after|
  indices = after.map { |cell| doors.definitions.index { |door| door.values_at(:x, :y) == cell } }
  source_index = source_doors.definitions.index { |door| door.values_at(:x, :y) == before.first }
  assert_equal([source_labels[source_index]], indices.map { |index| labels[index] }.uniq, 'Doorway was split into different loops or changed its original loop')
end
source_audio.close
audio.close
puts 'PASS 35 door cells in 13 original groups, open/close cycles, unchanged group loops, connected map, safe spawns and reachable loot'

[
  ['corridor', [158, 159, 160], 2, 3],
  ['room', [140, 141, 142], 4, 5]
].each do |name, ys, old_width, new_width|
  ys.each_with_index do |y, step|
    before_x, after_x = 2.5, 3.0
    after_y = generator.remap(y, rows)
    assert_equal(old_width, run_width.call(original, before_x.floor, y, 0))
    assert_equal(new_width, run_width.call(wider, after_x.to_i, after_y, 0))
    measured = [[original, before_x, y], [wider, after_x, after_y]].map do |map, x, cy|
      reflections = GameRoomDeathmatch::EchoGeometry.reflections(x, cy, 0, step, map: map, doors: GameRoomDeathmatch::Doors.new(map))
      lateral = reflections[:taps].select { |tap| tap[:position][0].abs > 0.3 }.sort_by { |tap| tap[:position][0] }
      assert_equal(2, lateral.length, 'Both lateral walls must produce a tap')
      lateral.map { |tap| tap[:delay] * 1000.0 }
    end
    assert(measured.transpose.all? { |before, after| after > before }, 'Widening did not lengthen both lateral delays')
    expected_ranges = name == 'corridor' ? [0.8..1.1, 0.8..1.1] : [2.1..2.4, 2.1..2.4]
    assert(measured.last.zip(expected_ranges).all? { |delay, range| range.cover?(delay) }, 'Actual centre delays changed')
    puts "ECHO #{name} step=#{step} (#{before_x},#{y})->(#{after_x},#{after_y}) lateral ms: #{measured.map { |pair| pair.map { |delay| delay.round(6) } }}"
  end
end
puts 'PASS walking centre echo evidence: longer lateral taps; three-wide corridor stays below 1.5 ms without changing acoustics'
