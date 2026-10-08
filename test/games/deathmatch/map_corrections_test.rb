require_relative '../../support/deathmatch_map_audit'
require_relative '../../../tools/import-rtr-maps'

failures = []
check = lambda do |name, &block|
  block.call
  puts "PASS #{name}"
rescue StandardError => error
  failures << name
  warn "FAIL #{name}: #{error.message}"
end
assert = ->(value, message) { raise message unless value }
portals = {
  'rtr_apartment' => [[7, 28, '2', 'adoor']],
  'rtr_bikemap' => [[0, 33, '-11', 'default'], [0, 34, '-11', 'default'], [0, 35, '-11', 'default'], [1, 33, '-11', 'default']],
  'rtr_club' => [[38, 88, '-', 'default']],
  'rtr_hm2' => [[21, 27, '-', 'default']],
  'rtr_masonsplace' => [[8, 14, '-', 'default']]
}
portals.each do |id, entries|
  check.call("#{id}: restored source-damaged doors") do
    map = GameRoomDeathmatch::Maps.fetch(id)
    doors = GameRoomDeathmatch::Doors.new(map)
    entries.each do |x, y, raw, label|
      assert.call(map.tile_at(x, y) == raw, 'source token was overwritten')
      index = doors.definitions.index { |door| door.values_at(:x, :y, :label) == [x, y, label] }
      assert.call(index && map.surface_at(x, y) == -1 && map.walkable?(x, y), "missing portal #{[x, y]}")
      assert.call(doors.enter(x, y).include?(index) && doors.open?(index), 'corrected door did not open')
      assert.call(doors.advance(2.0).include?(index) && !doors.open?(index), 'corrected door did not close')
    end
    assert.call(Digest::SHA256.hexdigest(RTRMapImporter.rebuild(map.data)) == map.data[:source_sha256], 'source bytes changed')
  end
end
check.call('justins house: label-first door groups do not consume the following category') do
  map = GameRoomDeathmatch::Maps.fetch('rtr_justins_house')
  [[38, 46, 'hdoor'], [53, 40, 'jjbathdoor'], [56, 38, 'jbdoor1']].each do |expected|
    assert.call(map.doors.any? { |door| door.values_at(:x, :y, :label) == expected }, "wrong door #{expected}")
  end
  assert.call(map.data[:doors].count { |door| door[:label] == '1' } == 2, 'raw parser evidence was changed')
end
%w[rtr_apartment rtr_building rtr_justins_house rtr_perilous rtr_hm2 rtr_housemap2].each do |id|
  check.call("#{id}: every loot candidate is reachable") do
    row = DeathmatchMapAudit.geometry(GameRoomDeathmatch::Maps.fetch(id))
    assert.call(row[:unreachable_loot_cells].empty?, "unreachable loot: #{row[:unreachable_loot_cells].first(3)}")
    assert.call(row[:loot_cells] > 0 && row[:valid_spawns], 'loot or spawns disappeared')
  end
end
check.call('hm2: formerly sealed 56-cell room joins the spawn component') do
  groups = DeathmatchMapAudit.components(GameRoomDeathmatch::Maps.fetch('rtr_hm2'))
  assert.call(groups.map(&:length) == [1060, 1], "wrong component sizes #{groups.map(&:length)}")
end
check.call('large map: first loot tick does not allocate a quarter million coordinates') do
  map = GameRoomDeathmatch::Maps.fetch('rtr_the_actual_rode_to_rage')
  map.spawns
  presents = GameRoomDeathmatch::Presents.new(map, random: Random.new(42))
  before = GC.stat(:total_allocated_objects)
  presents.advance(31.0)
  allocated = GC.stat(:total_allocated_objects) - before
  assert.call(allocated < 10_000, "first loot tick allocated #{allocated} objects")
  assert.call(presents.slots.all?(&:active), 'lazy sampling dropped slots')
  puts "ALLOCATIONS first large-map loot tick: #{allocated}"
end
check.call('compact loot sampling preserves original order and the next RNG value') do
  %w[rtr_arena rtr_squaremap rtr_destruction rtr_clocktower].each do |id|
    map = GameRoomDeathmatch::Maps.fetch(id)
    cells = map.surface_regions.flat_map do |region|
      next [] unless region[:surface] && region[:surface] > 0
      left, bottom, right, top = region[:bounds]
      (left.ceil...right.ceil).flat_map { |x| (bottom.ceil...top.ceil).map { |y| [x, y] } }
    end
    expected_rng, actual_rng = Random.new(12), Random.new(12)
    expected = GameRoomDeathmatch::Presents.count(map).times.map do
      x, y = cells.fetch(expected_rng.rand(cells.length))
      kind = expected_rng.rand(2) + 1
      [x, y, kind, kind == 1 ? 1 : expected_rng.rand(12)]
    end
    presents = GameRoomDeathmatch::Presents.new(map, random: actual_rng)
    presents.advance(31.0)
    assert.call(presents.slots.map { |item| item.to_a.first(4) } == expected, "#{id}: sample order changed")
    assert.call(expected_rng.rand == actual_rng.rand, "#{id}: RNG drifted")
  end
end
raise "#{failures.length} failed checks: #{failures.join(', ')}" unless failures.empty?
