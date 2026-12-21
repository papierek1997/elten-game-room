# frozen_string_literal: true
require_relative '../../../lib/power_empires/controls'
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
require_relative '../../support/power_empires_orders'
include GameRoomTest::Assertions

# W and Q select units that accept orders, not passive map scenery.
# Ctrl+W is the original explicit exception. Do not query the remote
# factory detail merely to enumerate the commandable buildings.
map=GameRoomPowerEmpires::Terrain.new(7,1,types:[:plain]*7,passages:[[0,1],[1,2],[2,3],[5,6]])
w=GameRoomPowerEmpires::World.new(map:map,starts:[0,6],deposits:{},workers:2,gold:100,wood:100)
seat=GameRoomPowerEmpires::Seat.new(w,0)
view=GameRoomPowerEmpires::Controls.new(seat)
a,b=seat.roster.select { |r| r[1]==:worker }.map(&:first)
hall=seat.roster.first.first
farm=w.send(:create,0,:farm,0)
fort=w.send(:create,0,:barracks,0)
second=w.send(:create,0,:farm,2)
island=w.send(:create,0,:farm,5)
foe=w.send(:create,1,:farm,1)
partial=w.send(:create,0,:farm,1,unfinished:true)
assert_equal([hall,fort.id],2.times.map { view.select(:buildings).first })
assert_equal([hall],view.select(:buildings))
assert_equal([fort.id],view.select(:buildings,step:-1))
assert(5.times.map { view.select(:all_buildings).first }.include?(farm.id))
assert(8.times.none? { view.keyboard_selection(:unit,local:true) && view.selection.first.first==farm.id })
view.directory_select([a,b]);cmd=view.actions.find { |c| c[0]==:repair_all }
assert(cmd)
assert_equal(:no_repairs,view.execute(cmd))
[farm,second,island,foe].each { |site| site.hp-=19 }
partial.hp=1
bank=seat.summary
assert_equal(:ok,view.execute(cmd))
120.times { w.step }
assert_equal([133.3,133.3,114.3,114.3,1],[farm,second,island,foe,partial].map { |v| v.hp.round(3) })
# Two 19-HP repairs at the original 0.622 HP and 0.010 of each
# resource per work step cost 0.620 gold and timber, not four timber.
assert_equal([bank[:gold]-1,bank[:wood]-1],[:gold,:wood].map { |k| seat.summary[k] })
assert_equal([380,380,0],w.instance_variable_get(:@economies)[0].instance_variable_get(:@change))
assert_equal([nil,nil],seat.roster.select { |r| [a,b].include?(r.first) }.map(&:last))
assert_equal(:ok,seat.order(:auto_repair,[a,b],false))
farm.hp-=12
16.times { w.step };assert_equal(121.3,farm.hp.round(3),'Finished workers must not silently start another assignment')
assert_equal(:workers,seat.order(:repair_all,[fort.id]))
assert_equal(:invalid,seat.order(:repair_all,[a],foe.id))

# A modifier travels over exactly the same sender-bound wire as an ordinary
# order. The second leg must not replace the first. A new normal order cancels
# queued work; a refused order must not discard it.
net=GameRoomPowerEmpires::Match.new(w,%w[A B]);n=seat.summary[:sequence]
packet=->(op,ids,arg) {net.receive('A',{'cmd'=>op,'ids'=>ids,'target'=>arg,'n'=>n+=1}).last}
assert_equal('ok',packet.call('move',[a],2))
assert_equal('ok',packet.call('modified',[a],['repair_all',nil,1]))
assert_equal([:move,2],seat.roster.find { |r| r[0]==a }.last)
assert_equal('selection',packet.call('move',[foe.id],3))
100.times { w.step };assert_equal(133.3,farm.hp)
assert_equal('ok',packet.call('move',[a],2))
assert_equal('ok',packet.call('modified',[a],['move',3,3]))
assert_equal('ok',packet.call('stop',[a],nil))
30.times { w.step };assert_equal(0,seat.roster.find { |r| r[0]==a }[2])
assert_equal('ok',packet.call('move',[a],2))
8.times { assert_equal('ok',packet.call('modified',[a],['move',0,1])) }
assert_equal('queue_full',packet.call('modified',[a],['move',1,1]))
assert_equal('ok',packet.call('stop',[a],nil))
# A converted unit must not run the former owner's pending orders.
assert_equal('ok',packet.call('modified',[a],['move',2,2]))
assert_equal('ok',packet.call('modified',[a],['move',3,1]))
converted=w.instance_variable_get(:@entities).fetch(a)
w.send(:convert_entity,converted,1)
assert(!w.instance_variable_get(:@order_queues).key?(a),'Orders survived a change of allegiance')
assert(!w.instance_variable_get(:@imperative_orders).key?(a),'Priority survived a change of allegiance')
# Explicitly forced movement ignores opportunistic fights, then restores
# automatic combat when the order finishes.
at=GameRoomPowerEmpires::Terrain.point(0,0)
hits=[false,true].map do |force|
  lane=GameRoomPowerEmpires::Terrain.new(8,1,types:[:plain]*8,passages:(0..6).map { |x| [x,x+1] })
  game=GameRoomPowerEmpires::World.new(map:lane,starts:[0,7],deposits:{},workers:1)
  f=game.send(:create,0,:infantry,0)
  enemy=game.send(:create,1,:farm,1)
  f.plot=enemy.plot=at
  s=GameRoomPowerEmpires::Seat.new(game,0)
  assert_equal(:ok,force ? s.order(:modified,[f.id],[:move,6,2]) : s.order(:move,[f.id],6))
  200.times { game.step; break if game.owned(0).any? { |id,_,at| id==f.id && at>=2 } }
  enemy.hp
end
assert(hits[0]<hits[1] && hits[1]==133.3,"Forced march did not change the encounter: #{hits}")
# The bot does not stop its economy or issue an offensive command while the
# opening is protected. This original map used to send an army on tick zero.
{easy:960,normal:480,hard:180}.each do |difficulty,limit|
  game=GameRoomPowerEmpires::HostedMatch.new(match_id:'grace',layout:'kel6',seed:17,accounts:%w[H Bot],owner:'H',bots:{1=>difficulty})
  game.extend(PowerEmpiresAcceptedOrders)
  # KEL6 is a flying opening: its first expedition is an advanced one.
  advanced=GameRoomPowerEmpires::CommanderTempo::ADVANCED_AFTER.fetch(difficulty)
  (advanced+360).times { game.step }
  # Compact journals intentionally retain human orders only. Observe accepted
  # bot commands at the authority boundary without changing that journal.
  rows=game.accepted_orders.select { |_,sender,_| sender=='Bot' }
  assert_equal(0,rows.find { |_,_,cmd| %w[work build train].include?(cmd['cmd']) }.first)
  first=rows.find { |_,_,cmd| cmd['cmd']=='advance' }
  assert(first && first[0]>=[limit,advanced].max && first[0]<advanced+360)
end
puts 'Commandable buildings, remote repair across sectors, idle workers, bounded order queues, priority and skirmish opening verified.'
