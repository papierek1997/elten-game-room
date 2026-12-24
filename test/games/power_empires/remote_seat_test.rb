require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../../lib/power_empires/controls'
require_relative '../../../lib/power_empires/scenarios'
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

# Apply the genuine authority protocol after serializing both directions,
# with independent scheduling of the command, receipt and client frame.
class RtsPrivateTestLane
  attr_reader :ready,:epoch,:log
  attr_accessor :lose_one
  def initialize(game,name)
    @game,@name=game,name
    @ready,@epoch=true,'private'
    @q,@out,@log={},{},[]
    @id=0
  end
  def request(type,arg)
    @id+=1
    @q[@id]=[type,arg]
    @id
  end
  def answered?(n);@out.key?(n);end
  def pending?(n);@q.key?(n);end
  def take(n);@out.delete(n);end
  def tick
    @q.to_a.each do |id,(type,arg)|
      @q.delete(id)
      arg=JSON.parse(JSON.generate(arg))
      @log<<[type,arg]
      val=type=='order' ? @game.order_receipt(@name,arg) : @game.query(@name,type,arg)
      if type=='order' && @lose_one
        @lose_one=false
        next
      end
      @out[id]=JSON.parse(JSON.generate(val))
    end
  end
end
# Pass the dragon order through the same command and roster wire format
# as a remote player. Both the owner and an opponent see it change layer.
pe=GameRoomPowerEmpires
sky=pe::World.new(**pe::Scenarios.skirmish(:crossroads,2))
d=sky.send(:create,1,:dragon,112)
sky.send(:create,0,:infantry,112)
fight=pe::Match.new(sky,%w[Alice Bob])
pilots=%w[Alice Bob].map { |name| RtsPrivateTestLane.new(fight,name) }
clock=0.0
seats=pilots.map { |radio| pe::RemoteSeat.new(radio,clock:->{clock}) }
poll=-> { 35.times { pilots.each(&:tick); seats.each(&:refresh); clock+=0.1 } }
poll.call
seats.each { |player| player.survey(112) }
poll.call
pilot=pe::Controls.new(seats.last)
pilot.goto(112)
pilot.select_one(d.id)
[[:fold_wings,true],[:spread_wings,false]].each do |op,grounded|
  assert_equal(:queued,pilot.execute([op,nil,[d.id]]))
  poll.call
  assert_equal([:ok],seats.last.take_receipts)
  assert_equal(op,seats.last.roster.find { |r| r.first==d.id }[5].first)
  12.times { sky.step }
  poll.call
  assert_equal(grounded,!!seats.last.automation_flags(d.id)[4])
  assert_equal(grounded,!!seats.first.objects(112).find { |r| r[0]==0 && r[1]==d.id }[10])
end

# Growth reaches both clients without a new unit ID, including cap waits.
sky.instance_variable_get(:@entities).each_value { |u| u.attack_at=20000 if u.sector==112 }
bank=sky.instance_variable_get(:@economies).last
bank.change_capacity(bank.occupied-bank.capacity)
[[1440,1,40,false],[3600,1,40,true],[3604,2,55,false],[14400,3,70,false]].each do |tick,stage,hp,waiting|
  bank.change_capacity(1) if tick==3604
  (tick-sky.tick).times { sky.step }
  poll.call
  assert_equal(stage,pilot.dragon_stage(d.id))
  assert_equal(waiting,seats.last.automation_flags(d.id)[6])
  assert_equal(hp,pilot.maximum_health(seats.last.roster.find { |r| r[0]==d.id }))
  assert_equal(stage,seats.first.objects(112).find { |r| r[0]==0 && r[1]==d.id }[11])
end

names = (1..8).map { |i| "Player#{i}" }
wide = {match_id: 'eight-seats', layout: :js13, seed: 1, accounts: names, owner: names.first}
host = GameRoomPowerEmpires::HostedMatch.new(**wide)
eighth_lane = RtsPrivateTestLane.new(host, names.last)
eighth = GameRoomPowerEmpires::RemoteSeat.new(eighth_lane)
3.times { eighth_lane.tick; eighth.refresh }
assert_equal(7, eighth.number)
assert(!eighth.summary.key?(:stone),'Ordinary maps must omit stone')
stone_map=GameRoomPowerEmpires::World.new(**GameRoomPowerEmpires::Scenarios.skirmish('jl4',2,seed:19))
stone_game=GameRoomPowerEmpires::Match.new(stone_map,%w[Alice Bob])
stone_lane=RtsPrivateTestLane.new(stone_game,'Bob')
guest=GameRoomPowerEmpires::RemoteSeat.new(stone_lane)
3.times { stone_lane.tick; guest.refresh }
assert_equal(0,guest.summary.fetch(:stone))
stone_map.instance_variable_get(:@economies).fetch(1).deposit(0,0,10)
stone_map.step
guest.send(:apply,:hello,nil,JSON.parse(JSON.generate(stone_game.query('Bob','hello'))))
assert_equal(10,guest.summary.fetch(:stone))
bad_hello = JSON.parse(JSON.generate(host.query(names.last,'hello'))).merge('seat'=>8)
eighth.send(:apply,:hello,nil,bad_hello)
assert_equal(7, eighth.number, 'Invalid ninth seat replaced an admitted player')
assert_raises(GameRoomPowerEmpires::HostedMatch::Invalid) { GameRoomPowerEmpires::HostedMatch.new(**wide.merge(accounts: names+['Ninth'])) }
w=GameRoomPowerEmpires::World.new(**GameRoomPowerEmpires::Scenarios.skirmish(:crossroads,2))
game=GameRoomPowerEmpires::Match.new(w,%w[Alice Bob])
lane=RtsPrivateTestLane.new(game,'Bob')
now=0.0
s=GameRoomPowerEmpires::RemoteSeat.new(lane,clock:->{now})
drive=->(n) { n.times { lane.tick;s.refresh;now+=0.1 } }
assert(!s.ready?)
drive.call(25)
assert(s.ready?)
assert_equal(1,s.number)
assert_equal([5,6,7,8],s.roster.map(&:first))
assert_equal(false,s.allied?(0))
assert_equal(15,s.width)
c=GameRoomPowerEmpires::Controls.new(s)
assert_equal(224,c.sector)
assert_equal([],s.ambient_sources(224)) unless s.instance_variable_get(:@ambient_time)
assert_equal([6],c.select(:idle))
assert_equal([6,7,8],c.select(:worker))
c.goto(0)
assert_equal(:loading,c.inspect_sector[:visibility])
drive.call(10)
assert_equal(:unknown,c.inspect_sector[:visibility])
assert_equal([],s.ambient_sources(0),'Cross-map jump must not bring the remote town hall with it')
assert_equal([],s.build_choices(0))
assert_equal([],s.take_receipts)
c.goto(224)
c.inspect_sector
drive.call(10)
# A delayed sector reply for the previous listening point must not replace
# the close-up requested in the meantime. Ordinary polling remains bounded.
west=GameRoomPowerEmpires::Terrain.point(-33,0); east=GameRoomPowerEmpires::Terrain.point(33,0)
s.ambient_sources(224,west)
s.refresh
s.ambient_sources(224,east)
drive.call(15)
assert(lane.log.any? { |kind,arg| kind=='sector' && arg==[224,0,east] })
assert_equal(JSON.parse(JSON.generate(w.ambient_sources(1,224,east))),s.ambient_sources(224,east))
# Listen from the home base while aiming in an unseen sector. Both are
# resolved in one authenticated query; the sound request cannot lift fog.
c.goto(0);c.inspect_sector
drive.call(22)
assert(lane.log.any? { |kind,arg| kind=='sector' && arg==[0,0,east,224] })
assert_equal(:unknown,c.inspect_sector[:visibility])
assert_equal(JSON.parse(JSON.generate(w.ambient_sources(1,224,east))),s.ambient_sources(224,east))
assert_equal(nil,game.query('Bob','sector',[0,0,east,w.map.width*w.map.height]))
c.goto(224);c.inspect_sector
s.ambient_sources(224);drive.call(6)
offer=c.actions.find { |kind,target,_| kind==:build && target.first==:farm }
lane.lose_one=true
assert_equal(:queued,c.execute(offer))
assert_equal(20,w.summary(1)[:gold],'A key press spent resources before acceptance')
drive.call(25)
assert_equal([:ok],s.take_receipts)
assert_equal(15,w.summary(1)[:gold])
assert_equal(20,w.summary(0)[:gold])
assert_equal(2,lane.log.count { |t,arg| t=='order' && arg['n']==1 })
180.times { w.step };drive.call(30)
assert(s.take_notices.any? { |_,action,_,item,_| action==:built && item==:farm })
assert_equal(:ok,game.receive('Bob',{'cmd'=>'rally','n'=>2,'target'=>224,'ids'=>[5]}).last.to_sym)
drive.call(20)
c.select(:buildings); c.actions
drive.call(20)
choice=c.actions.find { |kind,target,_| kind==:train && target==:worker }
assert_equal(:queued,c.execute(choice))
drive.call(15)
assert_equal([:ok],s.take_receipts)
assert_equal(:worker,w.factory(1,5)[:repeat])
# A newcomer does not borrow another player's seat, stock, effects or orders.
watch=RtsPrivateTestLane.new(game,'Spectator')
observer=GameRoomPowerEmpires::RemoteSeat.new(watch,clock:->{now})
3.times { watch.tick;observer.refresh;now+=0.1 }
assert(observer.observer?)
assert(!observer.ready?)
assert_equal(:unavailable,observer.order(:resign,[]))
assert_equal(:unavailable,observer.order(:stop,[5]))
assert_equal(['hello'],watch.log.map(&:first).uniq)
# Paging advances by real IDs, not a shifting index or a mutating request.
big=GameRoomPowerEmpires::World.new(**GameRoomPowerEmpires::Scenarios.skirmish(:crossroads,2),workers:24)
p1=big.roster_window(0,0,0)
p2=big.roster_window(0,p1['rows'].last.first,p1['ceiling'])
assert_equal(false,p1['done'])
assert_equal((1..16).to_a,(p1['rows']+p2['rows']).map(&:first))
assert_equal(nil,big.roster_window(0,26,25))
assert_equal(:ok,big.command(1,1,:formation,[49],[2,0]))
private_lane=RtsPrivateTestLane.new(GameRoomPowerEmpires::Match.new(big,%w[Alice Bob]),'Bob')
joining=GameRoomPowerEmpires::RemoteSeat.new(private_lane,clock:->{now})
16.times { break if joining.ready?;private_lane.tick;joining.refresh;now+=0.1 }
assert(joining.ready? && !joining.roster_complete?)
assert_equal((26..33).to_a,joining.roster.map(&:first))
assert_equal(big.owned_point(1,26),joining.owned_point(26))
assert_equal(nil,joining.owned_point(1))
view=GameRoomPowerEmpires::Controls.new(joining)
view.resume_navigation([224,[49],{2=>[49]},{49=>11},Hash.new(0)])
assert_equal([],view.selection)
30.times { break if joining.roster_complete?;private_lane.tick;joining.refresh;now+=0.1 }
assert(joining.roster_complete?)
assert_equal((26..50).to_a,joining.roster.map(&:first))
assert_equal([49],view.selection.map(&:first))
assert_equal([49],view.group(2))
# When a passenger boards, the private roster and their former position
# change together, not half way through downloading a large army.
ship=big.send(:lent_unit,1,:air_transport,224)
old_point=joining.owned_point(27)
assert(!old_point.nil?)
assert_equal(:ok,big.command(1,2,:load,[ship.id],27))
500.times { big.step; break if big.roster(1).find { |r| r[0]==27 }[5]&.first==:aboard }
70.times { break if joining.instance_variable_get(:@after)>=33;private_lane.tick;joining.refresh;now+=0.1 }
assert(joining.instance_variable_get(:@after)>=33)
assert_equal(old_point,joining.owned_point(27))
assert_equal(nil,joining.roster.find { |r| r.first==27 }[5])
70.times { break if joining.roster.any? { |r| r.first==ship.id };private_lane.tick;joining.refresh;now+=0.1 }
assert_equal([:aboard,ship.id],joining.roster.find { |r| r.first==27 }[5])
assert_equal(nil,joining.owned_point(27))

# The second page may disappear between requests when troops move out or the
# viewer loses sight. An old visible page may never survive a fogged reply.
late=RtsPrivateTestLane.new(game,'Bob')
paged=GameRoomPowerEmpires::RemoteSeat.new(late,clock:->{now})
5.times {late.tick;paged.refresh;now+=0.1}
paged.survey(224)
page={'sector'=>224,'page'=>0,'last'=>1,'visibility'=>'visible','terrain'=>'plain',
  'rows'=>[[0,'archer',9,2000]],'marks'=>[1234,nil,5600],'resources'=>[1,2],'build'=>['farm']}
paged.send(:apply,:sector,[224,0],page.merge('last'=>0))
assert_equal(1234,paged.target_point(224,[:deposit,0]))
assert_equal(5600,paged.target_point(224,[:plots]))
assert_equal(2000,paged.target_point(224,[:army,0,:archer]))
paged.send(:apply,:sector,[224,0],page)
paged.send(:apply,:sector,[224,1],page.merge('last'=>0,'visibility'=>'remembered',
  'rows'=>[],'resources'=>nil,'build'=>[]))
cleared=paged.survey(224)
assert_equal(:remembered,cleared[:visibility])
assert_equal({},cleared[:counts])
assert_equal(nil,paged.target_point(224,[:army,0,:archer]))
assert_equal(nil,paged.target_point(224,[:deposit,0]))
assert_equal([],paged.build_choices(224))
lookups=lane.log.count { |t,_| t=='landmark' }
drive.call(20)
assert_equal(lookups,lane.log.count { |t,_| t=='landmark' },'The chart must never poll on its own')
assert_equal(:pending,s.find_sector(224,'resources',1))
drive.call(15)
assert_equal([224,'resources',1,w.find_sector(1,224,'resources',1)],s.take_landmark)
assert_equal(nil,s.take_landmark,'A chart response must only move the cursor once')
s.find_sector(5,'enemy',1);s.refresh;s.cancel_landmark
drive.call(12)
assert_equal(nil,s.take_landmark,'A cancelled chart response moved the cursor')
assert_equal(w.tree.layer,s.tree.layer)
assert_equal(w.tree.plans(:tower),s.tree.plans(:tower))
assert_equal(:queued,s.order(:resign,[]))
drive.call(12)
w.step
assert_equal(0,w.outcome,'A guest must be able to withdraw their own army over the ordinary command channel')
puts 'Power Empires: genuine remote playfield adapter, changing fog, receipts/retry, production, paging and observer passed.'

# A remote group command reports the actual subset and cost deficit even
# before the next economy/roster poll has completed.
game=pe::World.new(map:pe::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),
  starts:[0,3],deposits:{},workers:1,gold:52,wood:235)
keep=game.send(:create,0,:keep,0)
guard=game.send(:create,0,:guard,0)
game.send(:create,0,:mill,0)
game.send(:create,0,:forge,0)
towers=Array.new(6) { game.send(:create,0,:watchpost,0).id }
radio=RtsPrivateTestLane.new(pe::Match.new(game,%w[Alice Bob]),'Alice')
guest=pe::RemoteSeat.new(radio,clock:->{clock})
sync=-> { 50.times { radio.tick;guest.refresh;clock+=0.1 } }
sync.call
guest.survey(0)
sync.call
assert_equal(:queued,guest.order(:attach_tower,[keep.id],guard.id))
sync.call
assert_equal([:ok],guest.take_receipts)
assert_equal([0,0,0,1],guest.automation_flags(keep.id)[4])
assert_equal(:queued,guest.order(:upgrade,towers,:cannon_tower))
sync.call
result,_,details=guest.take_order_results.first
assert_equal(:ok,result)
assert_equal([:upgrade,:cannon_tower,towers.first(5),6,[10,0]],details.first)
180.times { game.step }
sync.call
assert_equal([1,0,nil,nil],guest.automation_flags(keep.id)[4])
assert_equal(4,pe::Controls.new(guest).post_capacity(guest.roster.find { |r| r.first==keep.id }))
puts 'Private authority receipts and remote tower state passed.'

# The previous economy/sequence snapshot can arrive after a rejection.
# The next independent order must execute, not replay the same rejection.
class LateBaselineLane < RtsPrivateTestLane
  attr_accessor :hold
  def request(type,arg)
    id=super
    @held=id if @hold && type=='hello'
    id
  end
  def answered?(id); @hold && id==@held ? false : super; end
  def pending?(id); @hold && id==@held || super; end
end
battle=pe::World.new(**pe::Scenarios.skirmish(:crossroads,2))
late=LateBaselineLane.new(pe::Match.new(battle,%w[Alice Bob]),'Bob')
t=0.0
orders=pe::RemoteSeat.new(late,clock:->{t})
pump=->(n) { n.times { late.tick; orders.refresh; t+=0.1 } }
pump.call(5)
late.hold=true
t+=1.0
pump.call(2)
assert_equal(:queued,orders.order(:rally,[999],223))
assert_equal(:queued,orders.order(:rally,[5],223))
pump.call(2)
late.hold=false
pump.call(15)
assert_equal([1,2],late.log.filter_map { |op,arg| arg['n'] if op=='order' },'A stale baseline reused an already rejected order number')
assert_equal([:selection,:ok],orders.take_receipts)
assert_equal(2,battle.summary(1)[:sequence])
assert_equal(223,battle.factory(1,5)[:rally])

# A scout returns while the guest is paging through remembered contacts.
# The live tail must not be joined to remembered or unrelated sector data.
scout=pe::RemoteSeat.new(late,clock:->{t})
4.times { late.tick;scout.refresh;t+=0.1 }
scout.survey(224)
fog={'sector'=>224,'page'=>0,'last'=>1,'visibility'=>'remembered','terrain'=>'plain',
  'memory'=>[[0,'archer',2]],'exits'=>[[223,'path',1]]}
tail=page.merge('page'=>1,'objects'=>[[0,99,0,'archer',2200,0,0,1]])
scout.send(:apply,:sector,[224,0],fog)
scout.send(:apply,:sector,[224,1],tail)
assert_equal([224,0],scout.send(:sector_query))
assert_equal([],scout.objects(224))
assert_equal([],scout.build_choices(224))
scout.send(:apply,:sector,[224,0],page.merge('objects'=>[[0,99,0,'archer',2100,0,0,1]]))
scout.send(:apply,:sector,[224,1],tail)
assert_equal([99],scout.objects(224).map { |r| r[1] })
assert_equal(2200,scout.target_point(224,[:entity,99]))
scout.send(:apply,:sector,[224,0],page)
scout.send(:apply,:sector,[224,1],fog.merge('page'=>1))
assert_equal([],scout.objects(224))
assert_equal([224,0],scout.send(:sector_query))
assert_equal({},scout.survey(224)[:last_contacts])

# A second page in the same fog continues both contacts and geography.
scout.send(:apply, :sector, [224, 0], fog)
continuation = fog.merge('page'=>1, 'memory'=>[[0, 'infantry', 4]], 'exits'=>[])
scout.send(:apply, :sector, [224, 1], continuation)
remembered = scout.survey(224)
assert_equal({[0, :archer]=>2, [0, :infantry]=>4}, remembered[:last_contacts])
assert_equal([[223, :path, true]], remembered[:exits])
assert_equal([], scout.objects(224))
