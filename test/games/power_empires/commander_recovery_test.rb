# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
make=->(workers=3) { r::World.new(map:r::Terrain.new(8,1,types:[:plain]*8,passages:(0...7).map { |s| [s,s+1] }),starts:[0,7],deposits:{0=>[200,200]},workers:workers,gold:0,wood:0) }
w=make.call(2);seat=r::Seat.new(w,0)
12.times { w.send(:create,0,:farm,0) }
w.instance_variable_set(:@tick,120)
bot=r::Commander.new(seat,difficulty: :hard);bot.update
assert(bot.instance_variable_get(:@scouts).empty?,'Last two workers became scouts; buildings counted as an army')
w=make.call(4);seat=r::Seat.new(w,0)
w.instance_variable_set(:@tick,120)
bot=r::Commander.new(seat,difficulty: :hard);bot.update
scouts=bot.instance_variable_get(:@scouts)
assert_equal(1,scouts.size)
workers=w.instance_variable_get(:@owned)[0].values.select { |u| u.kind==:worker && !scouts.key?(u.id) }
workers.first(2).each { |u| w.send(:kill,u) }
w.instance_variable_set(:@tick,140);bot.update
assert(scouts.empty?,'Worker scout was not recalled after economic losses')
assert(seat.roster.select { |u| u[1]==:worker }.none? { |u| u[5]&.first==:scout },'Recalled scout retained its old journey')

# A fog-covered gate is approached before targeting, rather than holding an
# unreachable destination forever. All information comes from the bot's chart.
w=make.call; seat=r::Seat.new(w,0);bot=r::Commander.new(seat,difficulty: :normal)
army=3.times.map { w.send(:lent_unit,0,:infantry,0) }
chart=bot.instance_variable_get(:@chart)
4.times { |s| chart.observe(s,{ground:true,water:false,air:true,high:false,exits:[[s+1,:path,s!=3]]},0) }
chart.begin_turn(seat.roster,0)
bot.instance_variable_get(:@enemy)[4]=[0,true,false,0,true,1]
turn=r::Commander.const_get(:Turn).new(tick:1000,visible:[0],home:0)
bot.send(:advance_operation,turn,:land,seat.roster.select { |u| army.map(&:id).include?(u[0]) },4)
assert(army.all? { |u| u.order==[:advance,3] },'Army did not approach the reachable end of a remembered gate')

# An obsolete objective must not hide another reachable enemy.
bot.instance_variable_get(:@enemy)[2]=[0,true,false,0,false,0]
rows=seat.roster.select { |u| army.map(&:id).include?(u[0]) }
assert_equal(2,bot.send(:expedition_goal,{state: :attack,goal:7},:land,rows,0,chart.travelled(:land,0)))

# A gold mine can be safe while the haul crosses a known defended sector.
bot.instance_variable_get(:@contact_counts)[1]={guard:1}
assert(!bot.send(:economic_route_safe?,0,3),'Worker hauling crossed a known guard tower')
assert(!bot.send(:economic_route_safe?,2,3),'Unsafe origin was ignored for a new hauling route')
assert(bot.send(:economic_route_safe?,2,3,escaping:true),'Worker could not leave the threatened sector')
bot.instance_variable_get(:@contact_counts).clear
bot.instance_variable_get(:@enemy).clear
assert(bot.send(:economic_route_safe?,0,3),'A safe known route was rejected')

# The workshop requires a keep; saving its price cannot replace this step.
w=make.call(4);seat=r::Seat.new(w,0)
w.instance_variable_get(:@economies)[0].deposit(1000,1000)
%i[farm barracks mill forge].each { |kind| w.send(:create,0,kind,0) }
4.times { w.send(:lent_unit,0,:archer,0) }
w.send(:create,1,:guard,1)
w.instance_variable_set(:@tick,1000)
bot=r::Commander.new(seat,difficulty: :normal);bot.update
hall=seat.roster.find { |u| u[1]==:hall }
assert_equal(:upgrade,hall[5]&.first,'Siege development waited for a workshop without upgrading the hall')
puts 'Commander recovery: economic reserve, scout recall, remembered gate approach, reachable goal, guarded haul and siege prerequisites passed.'

# Once a small flying force knows an enemy settlement, its essential attack
# strength must not spend a summon's short lifetime scouting distant corners.
fliers=3.times.map { w.send(:lent_unit,0,:dragon,0) }
seat.order(:scout,[fliers.first.id],1)
bot.instance_variable_get(:@scouts)[fliers.first.id]=1
bot.instance_variable_get(:@enemy)[3]=[1000,true,false,0,true,0]
turn=r::Commander.const_get(:Turn).new(tick:1000,units:seat.roster,workers:seat.roster.select { |u| u[1]==:worker },home:0)
bot.send(:scout_front,turn)
assert((bot.instance_variable_get(:@scouts).keys & fliers.map(&:id)).empty?,'A necessary flyer was diverted from a known enemy settlement')
