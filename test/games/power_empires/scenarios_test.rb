require_relative '../../../lib/power_empires/scenarios'
require_relative '../../../lib/power_empires/world'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
GameRoomPowerEmpires::Scenarios::NAMES.each do |name|
  (2..8).each do |count|
    config = GameRoomPowerEmpires::Scenarios.skirmish(name, count, seed: 77)
    map, starts, deposits = config.values_at(:map, :starts, :deposits)
    assert_equal(count, starts.uniq.size)
    starts.each do |a|
      assert_equal(deposits[starts.first], deposits[a])
      assert(map.next_step(a,map.locate(map.width/2,map.height/2),:land),'The centre must have a land entrance')
      starts.each { |b| assert(map.next_step(a, b, :land), "#{name}: disconnected starts #{a}, #{b}") }
    end
    assert_equal(deposits, GameRoomPowerEmpires::Scenarios.skirmish(name, count, seed: 77)[:deposits])
    w = GameRoomPowerEmpires::World.new(**config, garrisons: Array.new(count) { {worker: 1, rider: 2} })
    assert_equal(5, w.summary(0)[:in_use])
    assert_equal(4, w.owned(0).size)
    assert_raises(ArgumentError) { GameRoomPowerEmpires::World.new(**config, garrisons: [{unknown: 9}]*count) }
  end
end
puts 'Power Empires: all 21 map/seat combinations, resources, routes and starting forces passed.'
