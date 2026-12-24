require_relative '../../../lib/power_empires/world'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
map = GameRoomPowerEmpires::Terrain.new(7, 1, types: [:plain] * 7, passages: (0...6).map { |s| [s, s+1] })
world = GameRoomPowerEmpires::World.new(map: map, starts: [0,6], deposits: {1 => [60,20], 5 => [6,5]})
hall, a, b, c = world.owned(0).map(&:first)
other = world.owned(1).first.first
assert_equal({visibility: :unknown}, world.survey(0, 6))
assert_equal(nil, world.factory(1, hall))
assert_equal(:selection, world.command(0,1,:train,[other],:worker))
assert_equal(:ok, world.command(0,2,:work,[a],[1,0]))
assert_equal(:ok, world.command(0,3,:work,[b],[1,1]))
assert_equal(:prerequisite,world.command(0,4,:build,[c],[:shipyard,1]),'Shipyards also need a mill')
assert_equal(:gap, world.command(0,6,:build,[c],[:farm,1]))
assert_equal(:ok, world.command(0,5,:build,[c],[:farm,1]))
assert_equal(:duplicate, world.command(0,5,:build,[c],[:farm,1]))
assert_equal([15,13], world.summary(0).values_at(:gold,:wood))
360.times { world.step; break if world.summary(0)[:housing]==9 && world.summary(0)[:wood]>13 }
assert_equal(9, world.summary(0)[:housing])
assert(world.summary(0)[:gold] > 15 && world.summary(0)[:wood] > 13, 'Workers did not bring resources back')
assert_equal(1, world.take_events(0).count { |e| e[1] == :built })
assert_equal(:ok, world.command(0,6,:move,[c],4))
220.times { world.step; break if world.owned(0).any? { |id,_,s| id==c && s==4 } }
assert_equal(:visible, world.survey(0,5)[:visibility])
assert_equal(:ok, world.command(0,7,:move,[c],0))
220.times { world.step; break if world.owned(0).any? { |id,_,s| id==c && s==0 } }
assert_equal({terrain: :plain, visibility: :remembered,last_contacts:{},wrap_exits:[],wrap_only_exits:[],water_edges:[],fresh_exits:[],
  exits:[[4,:path,true],[6,:path,true]],ground:true,water:false,air:true},world.survey(0,5),
  'Explored terrain keeps its known routes, not current enemy units or their positions')
assert_equal(:ok, world.command(0,8,:train,[hall],:worker))
40.times { world.step }
assert_equal(4, world.owned(0).count { |_, k, _| k == :worker })
assert_equal(1, world.take_events(0).count { |e| e[1] == :trained })
# Stop the repeating worker line while building the barracks: real recruits compete for food and gold.
assert_equal(:ok, world.command(0,9,:stop_training,[hall]))
assert_equal(:ok, world.command(0,10,:build,[c],[:barracks,0]))
361.times { world.step }
fort = world.owned(0).find { |_, k, _| k == :barracks }.first
200.times { break unless world.roster(0).find { |r| r[0]==fort }[4]; world.step }
assert_equal(:ok, world.command(0,11,:train,[fort],:infantry))
assert_equal(:ok, world.command(0,12,:rally,[fort],6))
# A defensive worker can escape a lost town. Scout and pursue that visible
# straggler; waiting forever on the empty site is not a winning order.
1600.times do |i|
  world.step; break if world.outcome
  next unless i%40==0
  army=world.roster(0).select { |r| r[1]==:infantry }
  next if army.empty?
  target=world.visible_sectors(0).find { |s| world.survey(0,s)[:counts].any? { |(owner,_),_| owner==1 } }
  world.command(0,world.summary(0)[:sequence]+1,:advance,army.map(&:first),target) if target
end
assert_equal(0, world.outcome, 'The last surviving side should win')
assert_equal(:finished, world.command(1,1,:move,[other],4))
puts 'Power Empires: normal world orders, scouting, fog, production, casualties and a full skirmish passed.'
