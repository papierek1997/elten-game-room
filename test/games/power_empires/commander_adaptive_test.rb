# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires

def economy_fixture(deposits:true)
  r=GameRoomPowerEmpires
  w=r::World.new(map:r::Terrain.new(12,1,types:[:plain]*12,passages:(0...11).map { |s| [s,s+1] }),
    starts:[0,11],deposits:deposits ? {0=>[2000,2000],11=>[2000,2000]} : {},workers:3,gold:30,wood:50)
  %i[farm farm barracks mill forge].each { |k| w.send(:create,0,k,0) }
  w
end

# Travel, arrival and waiting all retain the reconnaissance no-fire rule.
# It is a legal authenticated command, not direct entity manipulation by AI.
w=economy_fixture
scout=w.send(:lent_unit,0,:archer,3)
victim=w.send(:lent_unit,1,:worker,4)
victim.plot=scout.plot
victim.hp=1000
victim.order=[:hold]
scout.hp=1000
match=r::Match.new(w,%w[A B])
assert_equal([1,'ok'],match.receive('A',{'n'=>1,'cmd'=>'scout','ids'=>[scout.id],'target'=>4}))
160.times { w.step }
assert_equal(4,scout.sector)
assert_equal(1000,victim.hp,'Scout attacked on arrival')
assert_equal(:scout,scout.order.first)
assert_equal([2,'ok'],match.receive('A',{'n'=>2,'cmd'=>'focus_fire','ids'=>[scout.id],'target'=>[4,'worker',victim.id]}))
80.times { w.step }
assert(victim.hp<1000,'A later battle order did not restore combat')

# A growing useful economy exceeds five workers, but a deposit-free base
# does not fill population with idle miners. Every recruit is paid normally.
counts=[true,false].map do |deposits|
  w=economy_fixture(deposits:deposits); seat=r::Seat.new(w,0)
  bot=r::Commander.new(seat,difficulty: :normal,seed:19)
  1200.times { bot.update;w.step }
  seat.roster.count { |u| u[1]==:worker }
end
assert(counts[0]>5,"Useful jobs did not grow the economy: #{counts}")
assert_equal(3,counts[1],'Idle workers were recruited without reachable work')

# Easy can learn real military research after its delayed development gate.
w=economy_fixture; seat=r::Seat.new(w,0)
w.instance_variable_get(:@economies)[0].deposit(100,100)
4.times { w.send(:lent_unit,0,:archer,0) }
bot=r::Commander.new(seat,difficulty: :easy,seed:19)
900.times { bot.update;w.step }
assert(!seat.technologies[:known].include?(:shafts),'Easy researched before its development gate')
1000.times { bot.update;w.step }
assert(seat.technologies[:known].include?(:shafts),'Easy still omits military research')

# Hidden forces may not influence decisions or consume extra randomness.
traces=[false,true].map do |hidden|
  w=economy_fixture
  20.times { w.send(:lent_unit,1,hidden ? :dragon : :worker,10) }
  seat=r::Seat.new(w,0)
  orders=[]
  seat.define_singleton_method(:order) do |*args|
    identity=args[1].map { |id| row=roster.find { |u| u[0]==id }; [row[1],unit_number(id)] }
    result=super(*args);orders<<[summary[:tick],[args[0],identity,args[2]],result];result
  end
  bot=r::Commander.new(seat,difficulty: :hard,seed:33)
  160.times { bot.update;w.step }
  [orders,bot.instance_variable_get(:@rng).rand(100000)]
end
assert_equal(traces[0],traces[1],'Hidden army changed the legal-view strategy')
puts "Adaptive commander: persistent peaceful scouting, paid economy growth #{counts}, delayed easy research and hidden-input independence passed."

# Delayed scouting is measured in simulation ticks, independent of UI speed.
{easy:nil,normal:240,hard:120}.each do |level,earliest|
  w=economy_fixture
  3.times { w.send(:lent_unit,0,:archer,0) }
  seat=r::Seat.new(w,0)
  issued=[]
  seat.define_singleton_method(:order) do |*args|
    result=super(*args)
    issued<<[summary[:tick],args] if result==:ok
    result
  end
  bot=r::Commander.new(seat,difficulty:level)
  400.times { bot.update;w.step }
  scouting=issued.select { |_,args| args.first==:scout }
  if earliest
    assert(!scouting.empty?,"#{level} never sent reconnaissance")
    assert(scouting.first.first>=earliest,"#{level} revealed itself too early")
    assert(scouting.first.first<earliest+r::Commander::INTERVAL.fetch(level),'Scout missed the first permitted planning pass')
  else
    assert(scouting.empty?,'Easy sent an early scout')
    assert(bot.instance_variable_get(:@scouts).empty?,'Easy reserved a scout')
  end
end
puts 'Reconnaissance: no easy scout; normal after 60 game seconds, hard after 30.'

# Waiting after a retreat is peaceful, but never disables home defence.
w=economy_fixture
guard=w.send(:lent_unit,0,:archer,0)
guard.order=[:scout,0]
enemy=w.send(:lent_unit,1,:infantry,0)
enemy.plot=guard.plot; enemy.order=[:hold];enemy.hp=1000
seat=r::Seat.new(w,0)
bot=r::Commander.new(seat,difficulty: :normal)
w.step;bot.update
assert_equal(:advance,guard.order&.first,'A waiting soldier refused to defend its own base')
20.times { w.step }
assert(enemy.hp<1000,'Home defence emitted an order but never attacked')

# Once local gold is gone, revisit a remembered mine before ordering work.
# No live quantities are read from the hidden sector; the worker reveals it.
w=r::World.new(map:r::Terrain.new(12,1,types:[:plain]*12,passages:(0...11).map { |s| [s,s+1] }),
  starts:[0,11],deposits:{5=>[200,200],11=>[200,200]},workers:3,gold:30,wood:50)
%i[farm barracks mill forge].each { |k| w.send(:create,0,k,0) }
worker=w.instance_variable_get(:@owned)[0].values.find { |u| u.kind==:worker }
w.send(:reposition,worker,4)
seat=r::Seat.new(w,0)
orders=[]
seat.define_singleton_method(:order) do |*args|
  before=visible_sectors.dup
  result=super(*args)
  orders<<[args,result,before]
  result
end
bot=r::Commander.new(seat,difficulty: :easy)
w.step;bot.update
w.send(:reposition,worker,0)
w.step
assert(!seat.visible_sectors.include?(5))
800.times { bot.update;w.step }
assert(orders.any? { |args,result,_| args[0]==:work && args[2]==[5,0] && result==:ok },'Remembered gold was never mined')
assert(orders.none? { |args,_,visible| args[0]==:work && args[2]==[5,0] && !visible.include?(5) },'AI ordered work using a hidden mine')
assert(bot.instance_variable_get(:@scouts).empty?,'A mining trip became dedicated easy reconnaissance')
puts 'Economic recovery: a remembered mine is visited before legal work; no hidden live resource read or easy scout.'
