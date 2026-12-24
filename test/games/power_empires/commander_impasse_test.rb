# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires

# The nearby enemy has no direct road from B1. Moving around that edge
# must not erase the local attack and send the army back to its other goal.
map=r::Terrain.new(3,3,types:[:plain]*9,passages:[[0,3],[3,4],[4,1],[1,2],[4,5],[5,8],[4,7],[7,6]])
w=r::World.new(map:map,starts:[8,2,0],deposits:{},gold:0,wood:0)
seat=r::Seat.new(w,0)
force=[:catapult,:catapult,:infantry,:infantry,:infantry].map { |k| w.send(:lent_unit,0,k,1) }
tower=w.send(:create,2,:guard,0);tower.plot=r::Terrain.point(0,0)
lookout=w.send(:create,0,:farm,0);lookout.plot=r::Terrain.point(-45,-45)
bot=r::Commander.new(seat,difficulty: :hard)
# Roads have already been explored, as in the recorded late-game impasse.
chart=bot.instance_variable_get(:@chart)
9.times { |s| chart.observe(s,{ground:true,water:false,air:true,exits:map.exits(s).map { |to|[to,:path,true] }},0) }
turn=r::Commander.const_get(:Turn).new(tick:0,units:seat.roster,home:8,base:seat.roster.first,orcs:false,hall: :hall)
op={goal:2,ids:force.map(&:id),state: :attack,peak:0}
issued=[]
seat.define_singleton_method(:order) { |*args| result=super(*args);issued<<args if result==:ok;result }
1200.times do
  if w.tick%10==0
    turn.tick=w.tick;turn.units=seat.roster
    bot.send(:survey_front,turn)
    bot.send(:advance_operation,turn,:land,seat.roster.select { |u| force.any? { |f|f.id==u[0] } },2,operation:op)
  end
  w.step
  if force.any? { |u| u.sector==4 } && w.instance_variable_get(:@entities).key?(lookout.id)
    w.send(:kill,lookout)
  end
  break unless w.instance_variable_get(:@entities).key?(tower.id)
end
assert(!w.instance_variable_get(:@entities).key?(tower.id),"The detour never reached and destroyed the observed tower: #{op.inspect}; #{seat.roster.select { |u| force.any? { |f| f.id==u[0] } }.inspect}")
assert(issued.any? { |args| args[0]==:focus_fire && args[2].last==tower.id })

# A loaded flight with no overseas enemy and no unexplored frontier frees
# its passengers through the normal unload order; it does not spawn them.
w=r::World.new(map:map,starts:[8,2],deposits:{},gold:0,wood:0)
ship=w.send(:lent_unit,0,:air_transport,4)
passengers=3.times.map { w.send(:lent_unit,0,:archer,4) }
seat=r::Seat.new(w,0);bot=r::Commander.new(seat,difficulty: :hard)
assert_equal(:ok,seat.order(:embark,passengers.map(&:id),ship.id))
100.times {w.step}
assert(passengers.all? { |u|u.aboard==ship.id })
chart=bot.instance_variable_get(:@chart)
9.times { |s| chart.observe(s,{ground:true,water:false,air:true,exits:map.exits(s).map { |to|[to,:path,true] }},10000) }
chart.begin_turn(9.times.map { |s|[-s,:worker,s,4,false,nil] },10000)
chart.instance_variable_get(:@visited).keys.each { |s| chart.instance_variable_get(:@visited)[s]=10000 }
bot.send(:airlift,seat.roster.select { |u| u[0]==ship.id },seat.roster,[],8,chart.travelled(:land,8),10000)
100.times { w.step }
assert(passengers.all? { |u|u.aboard.nil? },'Completed survey left the flight loaded forever')
bot.send(:airlift,seat.roster.select { |u| u[0]==ship.id },seat.roster,seat.roster.select { |u|u[1]==:archer },4,chart.travelled(:land,4),10100)
assert(seat.roster.none? { |u| u[5]==[:embark,ship.id] },'A finished airlift loaded the same troops again without a destination')
puts 'AI impasse: persistent attack around a missing direct passage; safe release of an unnecessary airlift.'
