# frozen_string_literal: true
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

land=GameRoomPowerEmpires::Terrain.new(5,1,types:[:plain]*5,passages:(0...4).map { |s| [s,s+1] })
w=GameRoomPowerEmpires::World.new(map:land,starts:[0,4],deposits:{0=>[24,24]},workers:2,gold:30,wood:30)
s=GameRoomPowerEmpires::Seat.new(w,0)
hall,a,b=s.roster.map(&:first)
assert_equal(:ok,s.order(:tend,[a],0))
assert_equal(:ok,s.order(:build,[b],[:farm,0]))
160.times { w.step; break if s.roster.any? { |r| r[1]==:farm && !r[4] } }
farm=s.roster.find { |r| r[1]==:farm }
assert(farm && !farm[4],'A standing assignment did not help finish a building')
building=w.instance_variable_get(:@entities).fetch(farm[0])
building.hp-=24
80.times { w.step; break if building.hp==GameRoomPowerEmpires::World::BUILDINGS.fetch(:farm)[3] }
assert_equal(GameRoomPowerEmpires::World::BUILDINGS.fetch(:farm)[3],building.hp)
prior=s.summary
250.times { w.step }
assert(s.summary[:gold]>prior[:gold] && s.summary[:wood]>prior[:wood],'Worker failed to balance local supplies after repairs')
assert_equal(:ok,s.order(:auto_gather,[a,b],false))
assert_equal(:ok,s.order(:stop,[a,b]))
stopped=s.summary
60.times { w.step }
assert_equal(stopped.values_at(:gold,:wood),s.summary.values_at(:gold,:wood))
assert_equal(:workers,s.order(:tend,[hall],0))

game=GameRoomPowerEmpires::Match.new(w,%w[A B])
soldier=w.send(:create,0,:infantry,1)
enemy=w.send(:create,1,:worker,1)
other=w.send(:create,1,:farm,1)
point=GameRoomPowerEmpires::Terrain.method(:point)
soldier.plot,enemy.plot,other.plot=point.call(-37,0),point.call(35,0),point.call(-36,0)
assert_equal(:ok,s.order(:hold,[soldier.id]))
assert_equal(:ok,w.command(1,1,:mode_offensive,[enemy.id]))
assert_equal(:ok,w.command(1,2,:auto_repair,w.owned(1).select { |_,k| k==:worker }.map(&:first),false))
start=soldier.plot
9.times { w.step }
assert_equal(start,soldier.plot,'Standing ground must not chase an out-of-range enemy')
# The close farm would be the easier target. A specific focus order must
# disregard it, close on the worker and stop tracking after losing sight.
enemy.plot=point.call(35,-15)
hp=other.hp
assert_equal('ok',game.receive('A',{'cmd'=>'focus_fire','ids'=>[soldier.id],'n'=>s.summary[:sequence]+1,'target'=>[1,'worker']}).last)
100.times { w.step; break unless w.roster(1).any? { |r| r[0]==enemy.id } }
assert(w.roster(1).none? { |r| r[0]==enemy.id },'A valid focus order never reached its target')
assert_equal(hp,other.hp,'The soldier hit the farm while its chosen target was still there')
assert_equal(:no_target,s.order(:focus_fire,[soldier.id],[4,:hall]),'Unseen targets cannot be probed')
assert_equal(:no_target,s.order(:focus_fire,[soldier.id],[1,:not_a_unit]))
assert_equal(:selection,s.order(:hold,[hall]))
puts 'RTS: ongoing local work, construction help, repair, supplies, stop, hold and sight-limited focus fire passed.'
