# frozen_string_literal: true
require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../../lib/power_empires/controls'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
class FleetTestLane
  attr_reader :ready,:epoch
  def initialize(match)
    @match,@ready,@epoch,@pending,@answers,@seq=match,true,'fleet',{}, {},0
  end
  def request(type,arg); @seq+=1; @pending[@seq]=[type,arg]; @seq; end
  def answered?(id); @answers.key?(id); end
  def pending?(id); @pending.key?(id); end
  def take(id); @answers.delete(id); end
  def tick
    jobs=@pending; @pending={}
    jobs.each do |id,(type,arg)|
      wire=JSON.parse(JSON.generate(arg))
      result=type=='order' ? @match.order_receipt('A',wire) : @match.query('A',type,wire)
      @answers[id]=JSON.parse(JSON.generate(result))
    end
  end
end
pe=GameRoomPowerEmpires
map=pe::Terrain.new(6,2,types:[:plain]*6+[:sea]*6,passages:(0...5).map { |s| [s,s+1] })
w=pe::World.new(map:map,starts:[0,5],deposits:{},gold:500,wood:500)
yard=w.send(:create,0,:shipyard,0)
w.send(:create,0,:forge,0)
ship=w.send(:lent_unit,0,:boat,6)
enemy=w.send(:lent_unit,1,:boat,11)
local=pe::Seat.new(w,0)
assert_equal(:ok,local.order(:research,[yard.id],:hull))
100.times { w.step }
assert_equal(:ok,local.order(:pause_research,[yard.id]))
lane=FleetTestLane.new(pe::Match.new(w,%w[A B]))
now=0.0; remote=pe::RemoteSeat.new(lane,clock:->{now})
drive=-> { 50.times { lane.tick; remote.refresh; now+=0.1 } }
drive.call
assert(remote.ready?)
remote.factory(yard.id); drive.call
assert_equal(:hull,remote.factory(yard.id)[:paused_research])
assert_equal(500,remote.factory(yard.id)[:paused_remaining])
assert_equal(nil,remote.fleet_status(enemy.id))
assert_equal([:hull],remote.technologies[:ordered_research])
# A remote client should not have to wait for the usual 2-second technology
# poll after ordering or cancelling a project behind the paused one.
quick_refresh=-> { 9.times { lane.tick; remote.refresh; now+=0.1 } }
assert_equal(:queued,remote.order(:modified,[yard.id],[:research,:fireproof,1]))
quick_refresh.call
assert_equal([:hull,:fireproof],remote.technologies[:ordered_research])
assert(pe::Controls.research_taken?(remote.technologies,:fireproof))
assert_equal(:queued,remote.order(:cancel_job,[yard.id],:research))
quick_refresh.call
assert_equal([:hull],remote.technologies[:ordered_research])
assert(!pe::Controls.research_taken?(remote.technologies,:fireproof))
assert(remote.technologies[:available].include?(:fireproof))
assert_equal(:queued,remote.order(:resume_research,[yard.id]))
drive.call
500.times { w.step }
drive.call
assert(remote.technologies[:known].include?(:hull))
assert_equal([],remote.fleet_status(ship.id)[:equipment])
assert_equal(:queued,remote.order(:refit,[ship.id],:hull))
drive.call
40.times { w.step }
drive.call
assert_equal([:hull],remote.fleet_status(ship.id)[:equipment])
assert_equal(nil,remote.fleet_status(ship.id)[:refit])
assert_equal(nil,remote.fleet_status(enemy.id))
sub=w.send(:lent_unit,0,:submarine,6)
troop=w.send(:lent_unit,0,:catapult,0)
view=pe::Controls.new(remote)
view.goto(0)
view.inspect_sector
drive.call
view.directory_select([troop.id])
board=[:embark,sub.id,[troop.id]]
assert(!view.actions.include?(board))
assert_equal(:submerged,remote.fleet_status(sub.id)[:depth])
assert_equal(:queued,remote.order(:surface,[sub.id]))
drive.call
assert_equal(:surfacing,remote.fleet_status(sub.id)[:depth])
8.times { w.step }
drive.call
assert_equal(:surfaced,remote.fleet_status(sub.id)[:depth])
assert(view.actions.include?(board),'Remote crew cannot board from shore')
assert(view.actions.include?([:embark,ship.id,[troop.id]]))
assert_equal(:queued,remote.order(:submerge,[sub.id]))
drive.call
assert_equal(:diving,remote.fleet_status(sub.id)[:depth])
assert(!view.actions.include?(board))
assert_equal(:unavailable,view.execute(board))
8.times { w.step }
drive.call
assert_equal(:submerged,remote.fleet_status(sub.id)[:depth])
hall=w.instance_variable_get(:@owned)[0].values.find { |u| u.kind==:hall }
w.send(:create,0,:farm,0)
assert_equal(:housing,local.order(:train_once,[hall.id],:worker))
w.send(:create,0,:farm,0)
assert_equal(:ok,local.order(:train_once,[hall.id],:worker))
40.times { w.step }
drive.call
history=pe::Alerts.new
history.ingest(remote.take_notices,tick:remote.notice_tick,audible:false)
history.select_channel(:economy)
entry=history.browse(-1)
assert(entry && entry[1..4]==[:trained,0,:worker,1],'Remote economy history lost the completed recruitment')
w.send(:create,0,:barracks,0)
assert_equal(:ok,local.order(:upgrade,[hall.id],:keep))
assert_equal(:ok,local.order(:pause_upgrade,[hall.id]))
drive.call
remote.factory(hall.id); drive.call
assert_equal(:keep,remote.factory(hall.id)[:paused_upgrade])
assert_equal(:keep,remote.order_factory(hall.id)[:paused_upgrade])
assert_equal(:queued,remote.order(:resume_upgrade,[hall.id]))
drive.call
assert(remote.take_order_results.any? { |status,_,details,_| status==:ok && details&.any? { |d| d.first==:resume_upgrade } },'Remote upgrade receipt omitted its action')
map=pe::Terrain.new(8,2,types:[:plain]*8+[:sea]*8,passages:(0...7).map { |s| [s,s+1] })
w=pe::World.new(map:map,starts:[0,7],deposits:{})
ship=w.send(:lent_unit,0,:boat,11)
w.send(:reposition,ship,8)
lane=FleetTestLane.new(pe::Match.new(w,%w[A B]))
remote=pe::RemoteSeat.new(lane,clock:->{now})
drive.call
view=pe::Controls.new(remote)
view.goto(11)
view.inspect_sector
drive.call
assert_equal(:remembered,view.inspect_sector[:visibility])
assert_equal([3],view.inspect_sector[:shores])
view.directory_select([ship.id])
assert_equal(:queued,view.default_order([11,0,6,3]))
drive.call
assert_equal([:position,11,pe::Terrain.point(0,-48)],ship.order)
view.goto(0)
view.inspect_sector
drive.call
assert_equal([3],remote.navigation_survey(11)[:shores])
# No stale plot while a remote build is awaiting the host's next roster.
worker=remote.roster.find { |r| r[1]==:worker }.first
view.directory_select([worker])
w.instance_variable_get(:@economies).first.deposit(100,100)
point=remote.objects(0).find { |r| r[0]==2 }[1]
view.object=[0,[:plot,point]]
farm=-> { view.actions.find { |op,arg| op==:build && arg.first==:farm } }
assert_equal([:farm,0,point],farm.call[1])
assert_equal(:queued,view.execute(farm.call))
assert_equal(nil,view.object)
assert_equal([:farm,0],farm.call[1])
drive.call
assert_equal(:queued,view.execute(farm.call))
drive.call
sites=w.instance_variable_get(:@sites)[0].values.select { |u| u.kind==:farm }
assert_equal(2,sites.map(&:plot).uniq.size)
assert_equal(point,sites.first.plot)
# The fleet can span multiple private roster pages. Use only our live ships.
nearby=18.times.map { w.send(:lent_unit,0,:destroyer,8).id }
distant=2.times.map { w.send(:lent_unit,0,:destroyer,9).id }
w.send(:lent_unit,1,:destroyer,8)
drive.call
assert(remote.roster_complete?)
view.goto(8)
assert(view.directory_select([nearby.last]))
assert(view.keyboard_selection(:vehicle_group,local:true,all:true))
assert_equal(nearby.sort,view.selection.map(&:first).sort)
assert(view.keyboard_selection(:vehicle_group,all:true))
assert_equal((nearby+distant).sort,view.selection.map(&:first).sort)
puts 'Serialized private protocol: progress, fleet projection and orders to remembered shores passed.'
