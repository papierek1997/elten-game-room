# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/controls'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
fixture=->(tier,unfinished=false) do
  world=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),
    starts:[0,3],deposits:{},workers:1,gold:100,wood:100)
  hall=world.instance_variable_get(:@entities).values.find {|u| u.seat==0 && u.kind==:hall}
  world.send(:kill,hall)
  world.send(:create,0,tier,0,unfinished:unfinished) if tier
  seat=r::Seat.new(world,0)
  [world,seat,seat.roster.find {|row| row[1]==:worker}.first]
end

# Completed higher tiers also provide the lower-tier requirement. Incomplete
# construction and another player's hall do not unlock fortifications.
[[nil,false,false],[:hall,true,false],[:hall,false,true],[:keep,false,true],[:castle,false,true]].each do |tier,unfinished,allowed|
  world,seat,worker=fixture.call(tier,unfinished)
  before=seat.summary.values_at(:gold,:wood)
  assert_equal(allowed,world.build_choices(0,0).include?(:earthwork),"Earthwork menu: #{tier}, #{unfinished}")
  assert_equal(allowed ? :ok : :prerequisite,seat.order(:build,[worker],[:earthwork,0,1]))
  assert_equal(before,seat.summary.values_at(:gold,:wood),'Refused earthwork charged resources') unless allowed
end
world,seat,worker=fixture.call(nil)
assert(world.build_choices(0,0).include?(:gate),'A gate must be available without a hall')
assert_equal(:ok,seat.order(:build,[worker],[:gate,0,1]))

{earthwork:[:wall,:keep],wall:[:massive_wall,:castle],gate:[:massive_gate,:hall]}.each do |from,(to,minimum)|
  [nil,:hall,:keep,:castle].each do |tier|
    world,seat,_=fixture.call(tier)
    unit=world.send(:create,0,from,0)
    allowed=tier && [:hall,:keep,:castle].index(tier)>=[:hall,:keep,:castle].index(minimum)
    before=seat.summary.values_at(:gold,:wood)
    assert_equal(!!allowed,world.upgrade_choices(0,unit.id).include?(to),"Upgrade menu: #{from} with #{tier}")
    controls=r::Controls.new(seat);controls.directory_select([unit.id])
    assert_equal(!!allowed,controls.actions.any? {|c| c.first==:upgrade && c[1]==to})
    assert_equal(allowed ? :ok : :prerequisite,seat.order(:upgrade,[unit.id],to))
    assert_equal(before,seat.summary.values_at(:gold,:wood),'Refused upgrade charged resources') unless allowed
  end
end
%w[base orc quarry].each do |layer|
  tree=r::TechTree.for_layer(layer)
  r::FleetRules::FORTIFICATION_REQUIREMENTS.each do |kind,requirements|
    assert_equal(requirements,tree.list(kind,'requirements'),"#{layer}/#{kind}")
  end
end
puts 'Fortification prerequisites: build/upgrade menus, authoritative acceptance/refusal, no charges, completed higher tiers and map layers passed.'
