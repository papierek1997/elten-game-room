# frozen_string_literal: true
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
include GameRoomPowerEmpires

# Rules introduced with journal 28 and mission format 15. Every case also has
# to keep its old result under legacy_order_rules! where replay depends on it.
class GameRoomPowerEmpires::World
  def iv(name); instance_variable_get(:"@#{name}"); end
end
def field(types,deposits:{},legacy:false,passages:nil,**options)
  types=[:plain]*types if types.is_a?(Integer)
  passages||=(0...types.size-1).map { |i| [i,i+1] }
  w=World.new(**{map:Terrain.new(types.size,1,types:types,passages:passages,sector_width:12),starts:[0,types.size-1],deposits:deposits,
    workers:1,seed:4,gold:500,wood:500,objective:->(*) {nil}}.merge(options))
  w.legacy_order_rules! if legacy
  w
end
def own(w,kind,seat=0); w.iv(:owned)[seat].values.find { |u| u.kind==kind }; end
def steps(w,n); n.times { w.step }; end
def heard(w,seat=0); w.take_events(seat).map { |row| row[1] }; end
def manual(u); u.auto_repair=u.auto_gather=false; u; end

# An upgrade finished inside a vehicle or post leaves no sight behind.
[false,true].each do |legacy|
  w=field(7,legacy:legacy); s=Seat.new(w,0)
  %i[mill tower].each { |kind| w.send(:create,0,kind,0) }
  guard=w.send(:create,0,:guard,4)
  archer=w.send(:lent_unit,0,:archer,4)
  assert_equal(:ok,s.order(:upgrade,[archer.id],:dark_archer))
  assert_equal(legacy ? :ok : :no_passengers,s.order(:load_all,[guard.id],nil))
  steps(w,30)
  assert_equal(legacy,!!archer.aboard)
  # Older saves may still hold an upgrading passenger.
  w.send(:board_rider,guard,archer) unless legacy
  steps(w,1300)
  assert_equal(:dark_archer,archer.kind)
  w.send(:kill,guard); w.send(:kill,archer) if w.iv(:entities).key?(archer.id)
  assert_equal(legacy,w.visible?(0,4),'Phantom sight')
end

# A raw gather order carries no material. Suspending it for a repair must not
# stop the simulation, under any rules.
[false,true].each do |legacy|
  match=HostedMatch.new(match_id:'gather',layout: :crossroads,seed:3,accounts:%w[A B],owner:'A')
  w=match.world; w.legacy_order_rules! if legacy
  hall=own(w,:hall,1); hall.hp-=100
  assert_equal('ok',match.receive('B',{'n'=>1,'cmd'=>'gather','ids'=>[own(w,:worker,1).id],'target'=>hall.sector})[1])
  500.times { match.step }
  assert_equal(w.maximum_health(hall),hall.hp)
end

# Both armies fall in one tick after the neutral army of JS11 has gone.
[false,true].each do |legacy|
  match=HostedMatch.new(match_id:'draw',layout:'js11',seed:3,accounts:%w[A B],owner:'A')
  w=match.world; w.legacy_order_rules! if legacy
  5.times { match.step }
  w.iv(:owned).drop(2).each { |units| units.values.each { |u| w.send(:kill,u) } }
  match.step
  assert_equal(nil,w.outcome)
  [1,0].each { |seat| w.iv(:owned)[seat].values.each { |u| w.send(:kill,u) if World::BUILDINGS.key?(u.kind) } }
  match.step
  assert_equal(legacy ? 1 : :draw,w.outcome)
end

# A ship cannot walk to the priest who captured it.
w=field(%i[plain plain sea sea plain],passages:[[0,1]]); s=Seat.new(w,0)
w.iv(:known)[0][:conversion]=true
priest=w.send(:lent_unit,0,:priest,1); priest.plot=90*101+50; priest.mana=200; priest.hp=30
3.times { w.send(:lent_unit,0,:infantry,1).plot=95*101+50 }
ship=w.send(:lent_unit,1,:destroyer,2); ship.plot=20*101+50; ship.order=[:hold]
assert_equal(:ok,s.order(:cast,[priest.id],[:conversion,2,:destroyer,ship.id]))
steps(w,60)
assert_equal([0,nil],[ship.seat,ship.order])
enemy=w.send(:lent_unit,1,:boat,2); enemy.plot=30*101+50
steps(w,120)
assert(!w.iv(:entities).key?(enemy.id),'The captured destroyer did not fight')

# Boarding would be dropped when a refit ends, so it is refused at once.
w=field(%i[plain sea sea sea plain],passages:[]); s=Seat.new(w,0)
w.send(:create,0,:shipyard,0)
boat=w.send(:lent_unit,0,:boat,1); soldier=w.send(:lent_unit,0,:infantry,0)
w.iv(:known)[0][:hull]=true
assert_equal(:ok,s.order(:refit,[boat.id],:hull))
steps(w,4)
assert_equal(:vehicle_busy,s.order(:embark,[soldier.id],boat.id))
assert_equal(:vehicle_busy,s.order(:load_all,[boat.id],0))
steps(w,80)
assert_equal([:hull],w.fleet_status(0,boat.id)[:equipment])
assert_equal(:ok,s.order(:embark,[soldier.id],boat.id))

# A necromancer keeps walking when the scout who showed the body dies.
[false,true].each do |legacy|
  w=field(9,legacy:legacy)
  s=Seat.new(w,0); w.iv(:known)[0][:raise_dead]=true
  mage=w.send(:lent_unit,0,:necromancer,1); mage.mana=200
  scout=w.send(:lent_unit,0,:infantry,5); body=w.send(:lent_unit,1,:infantry,5)
  spot=body.plot; w.send(:kill,body); w.send(:set_order,scout,[:hold])
  assert_equal(:ok,s.order(:cast,[mage.id],[:raise_dead,5,spot]))
  steps(w,10); w.send(:kill,scout); steps(w,2)
  assert_equal(!legacy,!mage.order.nil?)
end

# Search: a vehicle that takes somebody aboard leaves the group, and a group
# that cannot meet is refused.
w=field(8); s=Seat.new(w,0)
soldier=w.send(:lent_unit,0,:infantry,1); carrier=w.send(:lent_unit,0,:air_transport,1); rider=w.send(:lent_unit,0,:infantry,1)
assert_equal(:ok,s.order(:search,[soldier.id,carrier.id]))
steps(w,8)
assert_equal(:ok,s.order(:embark,[rider.id],carrier.id))
steps(w,1500)
assert(heard(w).include?(:search_complete),'The rest of the group stopped searching')
w=field(%i[plain plain plain ocean ocean plain plain plain],passages:[[0,1],[1,2],[5,6],[6,7]])
pair=[1,5].map { |at| w.send(:lent_unit,0,:infantry,at).id }
assert_equal(:route,Seat.new(w,0).order(:search,pair))

# Standing jobs end aloud when their road closes and release the queue.
%i[work repair resume_build tend move patrol].each do |job|
  w=field(6,deposits:{4=>[50,50]}); s=Seat.new(w,0)
  unit=job==:patrol ? w.send(:lent_unit,0,:infantry,0) : manual(own(w,:worker))
  farm=w.send(:create,0,:farm,4); farm.hp-=50
  site=w.send(:create,0,:farm,4,unfinished:true)
  target={work:[4,0],repair:farm.id,resume_build:site.id}.fetch(job,4)
  assert_equal(:ok,s.order(job,[unit.id],target),job.to_s)
  steps(w,3); heard(w)
  assert_equal(:ok,s.order(:modified,[unit.id],[:move,1,1]))
  w.map.barrier(2,3,:all)
  steps(w,400)
  assert_equal([1,nil],[unit.sector,unit.order],job.to_s)
  assert_equal(1,heard(w).count(:route_closed),job.to_s)
end

# A repair ordered by the player waits for materials.
w=field(4,gold:0,wood:0); s=Seat.new(w,0)
hall=own(w,:hall); hall.hp=100; worker=manual(own(w,:worker))
assert_equal(:ok,s.order(:repair,[worker.id],hall.id))
steps(w,40)
assert_equal([:repair,hall.id],worker.order)
w.iv(:economies)[0].deposit(500,500); steps(w,2000)
assert_equal([w.maximum_health(hall),nil],[hall.hp,worker.order])

# A requested research starts again even if the recruit before it is cancelled.
w=field(4); s=Seat.new(w,0)
temple=w.send(:create,0,:temple,0); 6.times { w.send(:create,0,:farm,0) }; w.send(:create,0,:tower,0)
[[:research,:exorcism],[:pause_research,nil],[:train_once,:priest],[:resume_research,nil],[:cancel_training,nil]].each do |order,target|
  assert_equal(:ok,s.order(order,[temple.id],target),order.to_s)
  steps(w,3)
end
steps(w,600)
assert(w.iv(:known)[0][:exorcism])

# A chosen tree that ran out does not send the worker home.
match=HostedMatch.new(match_id:'node',layout:'jl1',seed:3,accounts:%w[A B],owner:'A')
w=match.world; worker=manual(own(w,:worker))
at=w.iv(:resource_nodes).each_index.find { |sq| (w.iv(:resource_nodes)[sq] || []).count { |m,_,_| m==1 }>1 && w.visible?(0,sq) &&
  w.map.next_step(worker.sector,sq,:land,w.team_for(0)) }
node=w.iv(:resource_nodes)[at].find { |m,_,_| m==1 }
w.iv(:stock)[at][1]-=node[1]-1; node[1]=1
left=w.iv(:stock)[at][1]
assert_equal(:ok,match.seat(0).order(:work,[worker.id],[at,1,node[2]]))
900.times { match.step }
assert_equal([:gather,at,1],worker.order&.first(3))
assert(w.iv(:stock)[at][1]<left-1)

# Boats land on a bridge just as they load from it.
types=[:plain]*5+%i[ocean ocean bridge ocean ocean]+[:plain]*5
[[7,2],[6,7]].each do |sea,land|
  w=World.new(map:Terrain.new(5,3,types:types,passages:[[5,6],[6,7],[7,8],[8,9]]),starts:[0,4],public_seats:2,deposits:{},workers:1,seed:42)
  boat=w.send(:lent_unit,0,:boat,sea); rider=w.send(:lent_unit,0,:infantry,1); w.send(:board_rider,boat,rider)
  assert_equal(:ok,Seat.new(w,0).order(:unload,[boat.id],land))
  steps(w,120)
  assert_equal([nil,land],[rider.aboard,rider.sector])
end

# A refused shuttle order must not reveal gold nobody has seen.
w=field(8,deposits:{5=>[90,0]}); s=Seat.new(w,0)
carrier=w.send(:lent_unit,0,:air_transport,0)
assert_equal([:deposit,:deposit],[5,4].map { |sq| s.order(:shuttle,[carrier.id],[sq,0]) })
w.iv(:charted_deposits)[0][5]=true
assert_equal(:no_crew,s.order(:shuttle,[carrier.id],[5,0]))

# Settings of a transport keep its queued journey.
w=field(6); s=Seat.new(w,0)
carrier=w.send(:lent_unit,0,:air_transport,0); w.send(:equip_unit,carrier,:air_positions)
w.send(:board_rider,carrier,w.send(:lent_unit,0,:infantry,0))
assert_equal(:ok,s.order(:move,[carrier.id],2))
assert_equal(:ok,s.order(:modified,[carrier.id],[:unload,5,1]))
assert_equal(:ok,s.order(:deck_mode,[carrier.id],:mixed))
assert_equal(1,w.iv(:order_queues)[carrier.id].size)

# Rescued passengers of a deserted submarine desert as well, and the owner of
# an ordinary one hears how many reached the shore.
w=field(%i[plain sea sea plain plain],passages:[[3,4]],starts:[0,4])
sub=w.send(:lent_unit,0,:submarine,1); sub.depth_state=:surfaced; sub.plot=3*101+50
6.times { w.send(:board_rider,sub,w.send(:lent_unit,0,:infantry,0)) }
heard(w); w.send(:kill,sub)
saved=w.iv(:owned)[0].values.count { |u| u.kind==:infantry }
row=w.take_events(0).find { |event| event[1]==:rescued }
assert_equal([0,[saved,6]],row[2,2])
puts 'Order rules: hidden sight, raw gathering, common defeat, captures, busy vehicles, unseen targets, search, closed roads, repairs, research, deposits, bridges, shuttles and rescue passed.'
