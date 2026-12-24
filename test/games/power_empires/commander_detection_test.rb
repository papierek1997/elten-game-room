# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
setup=-> do
  w=r::World.new(map:r::Terrain.new(12,1,types:[:plain]*12,passages:(0...11).map { |i| [i,i+1] }),
    starts:[0,11],deposits:{0=>[2000,2000],11=>[2000,2000]},workers:4,gold:1000,wood:1000)
  %i[keep farm farm farm barracks mill forge workshop].each { |k| w.send(:create,0,k,0) }
  seat=r::Seat.new(w,0)
  orders=[]
  seat.define_singleton_method(:order) { |*args| result=super(*args);orders<<args if result==:ok;result }
  [w,seat,r::Commander.new(seat,difficulty: :normal),orders]
end
w,seat,bot,orders=setup.call
hidden=w.send(:lent_unit,1,:dark_archer,10)
400.times { bot.update;w.step }
assert(!orders.any? { |a| a[0]==:train_once && a[2]==:air_transport },'Unseen army caused a detector purchase')

w,seat,bot,orders=setup.call
victim=w.instance_variable_get(:@owned)[0].values.find { |u| u.kind==:hall }
victim.plot=95*101+50; victim.hp=10000
hidden=w.send(:lent_unit,1,:dark_archer,1); hidden.plot=5*101+50; hidden.order=[:hold];hidden.hp=10000
assert(!seat.survey(1)[:counts].keys.any? { |_,kind| kind==:dark_archer })
1200.times { bot.update;w.step }
assert(orders.any? { |a| a[0]==:train_once && a[2]==:air_transport },'Damage without a visible attacker did not produce a detector')
assert(orders.any? { |a| a[0]==:scout && seat.roster.any? { |u| u[0]==a[1].first && u[1]==:air_transport } },'Detector never moved to cover the threatened sector')
# An aircraft at the sector centre cannot spot this shooter, but it can
# find it from the damaged town hall. The planner only knows its victim.
w,seat,bot,orders=setup.call
victim=w.instance_variable_get(:@owned)[0].values.find { |u| u.kind==:hall }
victim.plot=95*101+50
shooter=w.send(:lent_unit,1,:dark_archer,1)
shooter.plot=40*101+50
shooter.order=[:hold]
600.times do
  bot.update
  w.step
  break if shooter.hp<=0
end
assert(orders.any? { |a| a[0]==:position && a[2]==[0,victim.plot] },'Detector did not cover the known victim')
assert(shooter.hp<=0,'The hidden archer was never engaged')
puts 'AI detection: hidden army has no influence; observed unexplained damage triggers paid detection and positioning.'
