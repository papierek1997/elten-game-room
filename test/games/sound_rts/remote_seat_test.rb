require_relative '../../../lib/sound_rts/remote_seat'
require_relative '../../../lib/sound_rts/controls'
require_relative '../../../lib/sound_rts/scenarios'
require_relative '../../../lib/sound_rts/hosted_match'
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
      val=type=='order' ? @game.receive(@name,arg) : @game.query(@name,type,arg)
      if type=='order' && @lose_one
        @lose_one=false
        next
      end
      @out[id]=JSON.parse(JSON.generate(val))
    end
  end
end
names = (1..8).map { |i| "Player#{i}" }
wide = {match_id: 'eight-seats', layout: :js13, seed: 1, accounts: names, owner: names.first}
host = GameRoomRTS::HostedMatch.new(**wide)
eighth_lane = RtsPrivateTestLane.new(host, names.last)
eighth = GameRoomRTS::RemoteSeat.new(eighth_lane)
3.times { eighth_lane.tick; eighth.refresh }
assert_equal(7, eighth.number)
bad_hello = JSON.parse(JSON.generate(host.query(names.last,'hello'))).merge('seat'=>8)
eighth.send(:apply,:hello,nil,bad_hello)
assert_equal(7, eighth.number, 'Invalid ninth seat replaced an admitted player')
assert_raises(GameRoomRTS::HostedMatch::Invalid) { GameRoomRTS::HostedMatch.new(**wide.merge(accounts: names+['Ninth'])) }
w=GameRoomRTS::World.new(**GameRoomRTS::Scenarios.skirmish(:crossroads,2))
game=GameRoomRTS::Match.new(w,%w[Alice Bob])
lane=RtsPrivateTestLane.new(game,'Bob')
now=0.0
s=GameRoomRTS::RemoteSeat.new(lane,clock:->{now})
drive=->(n) { n.times { lane.tick;s.refresh;now+=0.1 } }
assert(!s.ready?)
drive.call(25)
assert(s.ready?)
assert_equal(1,s.number)
assert_equal([5,6,7,8],s.roster.map(&:first))
assert_equal(false,s.allied?(0))
assert_equal(15,s.width)
c=GameRoomRTS::Controls.new(s)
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
west=GameRoomRTS::Terrain.point(-33,0); east=GameRoomRTS::Terrain.point(33,0)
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
observer=GameRoomRTS::RemoteSeat.new(watch,clock:->{now})
3.times { watch.tick;observer.refresh;now+=0.1 }
assert(observer.observer?)
assert(!observer.ready?)
assert_equal(:unavailable,observer.order(:resign,[]))
assert_equal(:unavailable,observer.order(:stop,[5]))
assert_equal(['hello'],watch.log.map(&:first).uniq)
# Paging advances by real IDs, not a shifting index or a mutating request.
big=GameRoomRTS::World.new(**GameRoomRTS::Scenarios.skirmish(:crossroads,2),workers:24)
p1=big.roster_window(0,0,0)
p2=big.roster_window(0,p1['rows'].last.first,p1['ceiling'])
assert_equal(false,p1['done'])
assert_equal((1..16).to_a,(p1['rows']+p2['rows']).map(&:first))
assert_equal(nil,big.roster_window(0,26,25))
assert_equal(:ok,big.command(1,1,:formation,[49],[2,0]))
private_lane=RtsPrivateTestLane.new(GameRoomRTS::Match.new(big,%w[Alice Bob]),'Bob')
joining=GameRoomRTS::RemoteSeat.new(private_lane,clock:->{now})
16.times { break if joining.ready?;private_lane.tick;joining.refresh;now+=0.1 }
assert(joining.ready? && !joining.roster_complete?)
assert_equal((26..33).to_a,joining.roster.map(&:first))
assert_equal(big.owned_point(1,26),joining.owned_point(26))
assert_equal(nil,joining.owned_point(1))
view=GameRoomRTS::Controls.new(joining)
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
paged=GameRoomRTS::RemoteSeat.new(late,clock:->{now})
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
puts 'Sound RTS: genuine remote playfield adapter, changing fog, receipts/retry, production, paging and observer passed.'
