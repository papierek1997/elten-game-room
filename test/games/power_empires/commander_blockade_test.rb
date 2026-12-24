# frozen_string_literal: true
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
require_relative '../../support/power_empires_orders'
include GameRoomTest::Assertions

# KEL6, seed 7. A neutral patrol guards the rich deposit to the south
# of the town hall. Timber by the hall is out of range at the start.
pe=GameRoomPowerEmpires
game=pe::HostedMatch.new(match_id:'blockade',layout:'kel6',seed:7,accounts:%w[A B],
  owner:'A',bots:{0=>:normal,1=>:normal})
game.extend(PowerEmpiresAcceptedOrders)
810.times { game.step }
seat=game.seat(0)
bot=game.instance_variable_get(:@commanders)[0]
hall=seat.roster.find { |u| u[1]==:hall }
home=hall[2]
assert_equal(9,home)
assert(bot.send(:mine_danger,home).positive?)
wood=seat.objects(home).find { |r| r[0]==1 && r[2]==1 }
assert(wood[3].between?(1,49),'The local woodcutters never reached the forest')
assert(seat.roster.any? { |u| u[5]==[:gather,home,1] })
assert(!game.accepted_orders.any? { |_,player,cmd|
  player=='A' && cmd['cmd']=='work' && cmd['target'][0]==14
},'A guarded deposit is not a safe depot-side job')

turn_class=pe::Commander.const_get(:Turn)
# A blocked army needs a strike force, even if it can afford four circles.
turn=turn_class.new(units:seat.roster,air_blockade:true,spell_route:true)
assert_equal(5,turn.units.count { |u| u[1]==:mage })
assert_equal(1,bot.send(:available_keepers,turn).count { |u| u[1]==:mage })
turn.air_blockade=false
assert_equal(5,bot.send(:available_keepers,turn).count { |u| u[1]==:mage })

# Move one enemy just across the edge, in range of the timber. The
# decision must follow visible coordinates, not only the dragon count.
safe=-> {
  turn=turn_class.new(units:seat.roster,visible:seat.visible_sectors,home:home,local_jobs:{},air_blockade:true)
  bot.send(:local_haul_safe?,turn,home,1)
}
assert(safe.call)
dragon=seat.objects(14).find { |r| r[0]==0 && r[3]==:dragon }
enemy=game.world.instance_variable_get(:@entities).fetch(dragon[1])
previous=enemy.plot
enemy.plot=(wood[1]/101)*101
assert(!safe.call,'Gatherers would be exposed to dragon fire')
enemy.plot=previous
assert(safe.call,'The last threat check must not persist across turns')

# Compact journals made before the blockade planner must keep their
# original decisions, even on a map which exercises the new policy.
old=pe::HostedMatch.new(match_id:'blockade',layout:'kel6',seed:7,accounts:%w[A B],
  owner:'A',bots:{0=>:normal,1=>:normal})
old.instance_variable_set(:@commanders,2.times.to_h { |i|
  [i,pe::Commander.new(old.seat(i),difficulty: :normal,seed:7+i,strategy:11)]
})
810.times { old.step }
assert_equal(50,old.seat(0).objects(home).find { |r| r[0]==1 && r[2]==1 }[3])
# A summoned flight approaching an undefended building should not turn
# aside into the stronger patrol next door. A regular force still uses
# its usual contact priorities. Both decisions see the very same map.
map=pe::Terrain.new(3,3,types:[:plain]*9,passages:[[3,4],[4,7],[4,5],[5,8],[4,1],[1,2]])
world=pe::World.new(map:map,starts:[8,2],deposits:{},gold:0,wood:0)
flight=world.send(:lent_unit,0,:dragon,4)
3.times { world.send(:lent_unit,1,:dragon,7) }
farm=world.send(:create,1,:farm,3)
pilot=pe::Seat.new(world,0)
commander=pe::Commander.new(pilot,difficulty: :hard)
turn=turn_class.new(tick:0,units:pilot.roster,home:8,orcs:false,hall: :hall)
commander.send(:survey_front,turn)
units=turn.units.select { |u| u[0]==flight.id }
pick=->(temporary) {
  op={goal:3,state: :attack,summoned:temporary}
  commander.send(:advance_operation,turn,:air,units,3,operation:op)
  op[:contact]
}
assert_equal([7,:dragon],pick.call(false).first(2))
assert_equal([3,:farm,farm.id],pick.call(true))
puts 'Guarded supplies, hauling range, legacy planner and summoned flight priorities passed.'
