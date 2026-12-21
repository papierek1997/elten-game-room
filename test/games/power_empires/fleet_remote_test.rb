# frozen_string_literal: true
require_relative '../../../lib/power_empires/remote_seat'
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
hall=w.instance_variable_get(:@owned)[0].values.find { |u| u.kind==:hall }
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
puts 'Serialized private protocol: paused progress, resume receipt, retrofit and owner-only fleet projection passed.'
