require_relative '../../../lib/power_empires/match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
base=GameRoomPowerEmpires::TechTree.for
quarry=GameRoomPowerEmpires::TechTree.for('jl4')
assert_equal([15,0,2,nil],base.plans(:barracks).find { |p| p[1]==:rider }[2])
assert(base.plans(:barracks).find { |p| p[1]==:rider }[3].include?(:stables))
assert_equal([10,15],base.plans(:hall).find { |p| p[1]==:keep }[2])
assert(base.plans(:tower).none? { |p| p[1]==:stone_golem })
assert_equal(10,quarry.plans(:tower).find { |p| p[1]==:stone_golem }[2][3])
land = GameRoomPowerEmpires::Terrain.new(7,2,types: [:plain]*7 + [:river]*7,
  passages: (0...6).map { |p| [p,p+1] })
battle = GameRoomPowerEmpires::World.new(map:land,starts:[0,6],deposits:{},gold:200,wood:200,
  garrisons: [{worker:3,mage:1},{infantry:3}])
orders = GameRoomPowerEmpires::Match.new(battle,%w[North South])
n = 0
order = ->(cmd,ids,target) {
  orders.receive('North',{'n'=>(n+=1),'cmd'=>cmd,'ids'=>ids,'target'=>target}).last
}
hall,w1,w2,w3,mage = battle.owned(0).map(&:first)
assert_equal('prerequisite',order.call('build',[w1],['castle',0]))
assert_equal('prerequisite',order.call('build',[w1],['shipyard',0]))
assert_equal('ok',order.call('build',[w2],['mill',0]))
assert_equal('ok',order.call('build',[w3],['barracks',1]))
500.times { battle.step; break if battle.roster(0).none? { |r| r[4] } }
lookup = ->(kind) { battle.owned(0).find { |_,k,_| k==kind }&.first }
mill = lookup.call(:mill)
assert_equal('ok',order.call('build',[w1],['shipyard',0]))
500.times { battle.step; break if battle.roster(0).none? { |r| r[4] } }
assert_equal('ok',order.call('research',[mill],'shafts'))
paid = battle.summary(0)[:gold]
assert_equal('known',order.call('research',[mill],'shafts'))
assert_equal(paid,battle.summary(0)[:gold])
assert_equal('ok',order.call('research',[mill],'longbows'))
assert_equal(1,battle.factory(0,mill)[:queued])
assert_equal('ok',order.call('cancel_job',[mill],nil))
assert_equal(paid,battle.summary(0)[:gold])
assert_equal('ok',order.call('train',[lookup.call(:shipyard)],'boat'))
assert_equal('prerequisite',order.call('train',[lookup.call(:barracks)],'rider'))
assert_equal('ok',order.call('build',[w1],['farm',1]))
assert_equal('prerequisite',order.call('build',[w2],['keep',1]))
assert_equal('ok',order.call('rally',[hall],2))
assert_equal('ok',order.call('upgrade',[hall],'keep'))
assert_equal('ok',order.call('build',[w2],['forge',1]))
721.times { battle.step }
assert_equal([:shafts],battle.technologies(0)[:known])
assert_equal([],battle.technologies(1)[:known])
ship = lookup.call(:boat)
assert_equal('shore',order.call('embark',[w1,w2],ship))
assert_equal('ok',order.call('move',[w1,w2],0))
200.times { battle.step; break if battle.roster(0).select { |u| [w1,w2].include?(u[0]) }.all? { |u| u[2]==0 } }
assert_equal('ok',order.call('embark',[w1,w2],ship))
200.times { battle.step; break if battle.roster(0).count { |u| u[5]==[:aboard,ship] }==2 }
assert_equal(2,battle.roster(0).count { |u| u[5] == [:aboard,ship] })
assert_equal('selection',order.call('move',[w1],1))
assert_equal('ok',order.call('unload',[ship],5))
assert_equal(2,battle.roster(0).count { |u| u[5]==[:aboard,ship] },'Remote unloading teleported its passengers')
assert_equal('ok',order.call('move',[ship],10))
360.times { battle.step; break if battle.roster(0).any? { |u| u[0]==ship && u[2]==10 } }
assert_equal(10,battle.roster(0).find { |u| u[0] == w1 }[2])
assert_equal('ok',order.call('unload',[ship],3))
100.times { battle.step; break if battle.roster(0).none? { |u| u[5]==[:aboard,ship] } }
assert_equal([3,3],battle.roster(0).select { |u| [w1,w2].include?(u[0]) }.map { |u| u[2] })
assert_equal(hall,lookup.call(:keep),'Upgrading the town hall must preserve its location and identity')
assert_equal(2,battle.factory(0,hall)[:rally],'Upgrading a building must preserve its rally point')
assert_equal('prerequisite',order.call('build',[w3],['tower',1]))
assert_equal('ok',order.call('build',[w3],['stables',2]))
400.times { break if battle.roster(0).any? { |r| r[1]==:stables && !r[4] }; battle.step }
assert_equal('ok',order.call('upgrade',[hall],'castle'))
1441.times { battle.step }
assert_equal(hall,lookup.call(:castle))
assert_equal('ok',order.call('build',[w3],['tower',1]))
500.times { break if battle.roster(0).any? { |r| r[1]==:tower && !r[4] }; battle.step }
assert_equal('spell',order.call('cast',[mage],['recall',3]))
assert_equal('ok',order.call('research',[lookup.call(:tower)],'recall'))
481.times { battle.step }
assert_equal('no_target',order.call('cast',[mage],['recall',0]))
landing_point=battle.owned_point(0,w1)
assert_equal('ok',order.call('cast',[mage],['recall',3,landing_point]))
assert_equal([0,0],battle.roster(0).select { |u| [w1,w2].include?(u[0]) }.map { |u| u[2] })
assert_equal('cooldown',order.call('cast',[mage],['recall',3]))
puts 'Power Empires: prerequisites, research, spells, pauses for housing and a shore-to-shore transport passed.'
