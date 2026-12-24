# frozen_string_literal: true
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../../lib/power_empires/campaign'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
R=GameRoomPowerEmpires
LEFT=R::Terrain.point(-35,0)
RIGHT=R::Terrain.point(35,0)
CENTER=R::Terrain::CENTER
def game(nodes=[[0,50,LEFT],[0,50,RIGHT]])
  map=R::Terrain.new(3,3,types:[:plain]*9,passages:[[0,1],[1,2],[2,5],[5,4],[4,3],[3,6],[6,7],[7,8]])
  w=R::World.new(map:map,starts:[0,8],deposits:{0=>[nodes.select { |m,_,_| m==0 }.sum { |_,q,_| q },100]},workers:1,objective:->(*) { nil })
  w.instance_variable_set(:@resource_nodes,Array.new(9) { [] }); w.instance_variable_get(:@resource_nodes)[0]=nodes.map(&:dup)
  u=w.instance_variable_get(:@entities).values.find { |v| v.seat==0 && v.kind==:worker }
  u.auto_gather=false; u.auto_repair=false; u.plot=LEFT
  hall=w.instance_variable_get(:@depots)[0].values.first; hall.plot=RIGHT
  [w,R::Seat.new(w,0),u,hall]
end
def first_extraction(w,u)
  300.times { w.step; return u.work_node[2] if u.work_node }
  raise 'Worker never began extraction'
end

# The haul wins over proximity to the worker or the source array order.
w,s,u,hall=game
before=s.summary[:gold]
assert_equal(:ok,s.order(:work,[u.id],[0,0]))
assert_equal(RIGHT,first_extraction(w,u))
300.times { w.step; break if s.summary[:gold]>before }
assert_equal(before+1,s.summary[:gold])
assert_equal(50,w.instance_variable_get(:@resource_nodes)[0][0][1])

# Point IDs break equal-distance ties, even when map enumeration is reversed.
w,s,u,hall=game([[0,50,RIGHT],[0,50,LEFT]]); hall.plot=CENTER
s.order(:work,[u.id],[0,0]); assert_equal(LEFT,first_extraction(w,u))
# A specifically selected deposit is not replaced by a more profitable one.
w,s,u,hall=game; s.order(:work,[u.id],[0,0,LEFT])
assert_equal(LEFT,first_extraction(w,u))

# Choose after arrival: a new depot built during the journey can change the haul.
w,s,u,hall=game; w.send(:reposition,u,1); u.plot=CENTER
s.order(:work,[u.id],[0,0]); w.step
assert(u.work_node.nil?)
closer=w.send(:create,0,:hall,0); closer.plot=LEFT
assert_equal(LEFT,first_extraction(w,u))

# Gathering work for many workers reuses the same route/deposit assessment.
w,s,u,hall=game
calls=0
flow=w.map.method(:flow)
w.map.define_singleton_method(:flow) { |*args| calls+=1; flow.call(*args) }
100.times { assert_equal(RIGHT,w.send(:resource_node_for,u,0,0,nil)[2]) }
assert_equal(1,calls,'Workers repeated the same depot route search')

# Enemy/unfinished buildings and a depot for a different material do not count.
w,s,u,hall=game; hall.plot=LEFT
mill=w.send(:create,0,:mill,0); mill.plot=RIGHT
unfinished=w.send(:create,0,:hall,0,unfinished:true); unfinished.plot=RIGHT
enemy=w.send(:create,1,:hall,0); enemy.plot=RIGHT
u.plot=RIGHT
assert_equal(hall,w.send(:store_for,u,0))
assert_equal(mill,w.send(:store_for,u,1))
assert_equal(LEFT,w.send(:resource_node_for,u,0,0,nil)[2])

# Equal haul lengths select the lower depot ID; same-sector position matters.
w,s,u,hall=game; hall.plot=LEFT
second=w.send(:create,0,:hall,0); second.plot=RIGHT
u.plot=CENTER; assert_equal(hall,w.send(:store_for,u,0))
u.plot=RIGHT; assert_equal(second,w.send(:store_for,u,0))
# The allied depot is eligible but credits still go to the carrying player.
map=R::Terrain.new(3,1,types:[:plain]*3,passages:[[0,1],[1,2]])
w=R::World.new(map:map,starts:[0,1,2],teams:[0,0,1],deposits:{0=>[100,0]},workers:1,objective:->(*) { nil })
u=w.instance_variable_get(:@entities).values.find { |v| v.seat==0 && v.kind==:worker }
own=w.instance_variable_get(:@depots)[0].values.first; own.plot=LEFT
ally=w.send(:create,1,:hall,0); ally.plot=RIGHT; u.plot=RIGHT
u.auto_gather=false; u.cargo=[0,1]
s=R::Seat.new(w,0); before=[w.summary(0)[:gold],w.summary(1)[:gold]]
s.order(:work,[u.id],[0,0]); w.step
assert_equal([before[0]+1,before[1]],[w.summary(0)[:gold],w.summary(1)[:gold]])

# A geometrically nearby depot behind a detour loses to the shorter real route.
w,s,u,hall=game; w.send(:kill,hall)
far=w.send(:create,0,:hall,2); far.plot=CENTER
detour=w.send(:create,0,:hall,3); detour.plot=CENTER
u.plot=CENTER; assert_equal(far,w.send(:store_for,u,0))
assert_equal(RIGHT,w.send(:resource_node_for,u,0,0,nil)[2])
w.map.barrier(1,2,:wall); w.step
assert(w.send(:store_for,u,0).nil?,'An unreachable store was selected')
w.map.barrier(1,2,nil); w.step
assert_equal(far,w.send(:store_for,u,0))

# Exhaustion during one step invalidates a shared choice for later workers.
w,s,u,hall=game([[0,50,LEFT],[0,1,RIGHT]])
u.plot=RIGHT; s.order(:work,[u.id],[0,0]); first_extraction(w,u)
v=w.send(:create,0,:worker,0); v.auto_gather=false; v.auto_repair=false; v.plot=RIGHT
s.order(:work,[v.id],[0,0])
40.times { w.step; break if u.cargo }
assert_equal([0,1],u.cargo)
assert_equal(LEFT,w.send(:resource_node_for,v,0,0,nil)[2])
assert(w.instance_variable_get(:@resource_nodes)[0].all? { |_,q,_| q.positive? })

# Replacing/destroying a store changes the next choice without losing a load.
w,s,u,hall=game
replacement=w.send(:create,0,:hall,0); replacement.plot=LEFT
w.send(:resource_node_for,u,0,0,nil)
w.send(:kill,hall); w.step
assert_equal(LEFT,w.send(:resource_node_for,u,0,0,nil)[2])
u.cargo=[0,1]; w.send(:kill,replacement)
s.order(:work,[u.id],[0,0]); w.step
assert_equal([0,1],u.cargo)
restored=w.send(:create,0,:hall,0); restored.plot=u.plot; before=s.summary[:gold]
w.step; assert_equal(before+1,s.summary[:gold]); assert(u.cargo.nil?)

# Old rules remain available to old journals, independently of construction.
w,s,u,hall=game; w.legacy_gathering_rules!
s.order(:work,[u.id],[0,0]); assert_equal(LEFT,first_extraction(w,u))
w,s,u,hall=game; w.legacy_gathering_rules!; hall.plot=LEFT
second=w.send(:create,0,:hall,0); second.plot=RIGHT; u.plot=RIGHT
assert_equal(hall,w.send(:store_for,u,0),'Old saves must keep the original depot ID tie break')
[5,6,7].each do |format|
  original=R::Campaign.open(0,seed:181)
  original.journal.load(original.journal.snapshot.merge('format'=>format)); original.journal.advance
  seat=original.journal.controller; id=seat.roster.find { |r| r[1]==:worker }.first
  seat.order(:work,[id],[seat.roster.first[2],0]); 300.times { original.step }
  saved=original.journal.snapshot
  copy=R::Campaign.open(0,seed:181); copy.journal.load(saved)
  until copy.journal.advance(budget:16); end
  60.times { original.step; copy.step }
  assert_equal(format,copy.journal.snapshot['format'])
  assert_equal(original.world.summary(0),copy.world.summary(0))
  assert_equal(original.world.roster(0),copy.world.roster(0))
end
puts 'Deposit/depot haul routes, stable ties, explicit orders, depletion, allies, blocked routes and old/new saves passed.'
