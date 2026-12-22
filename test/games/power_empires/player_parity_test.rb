# frozen_string_literal: true
require_relative '../../../lib/power_empires/controls'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

land=GameRoomPowerEmpires::Terrain.new(8,1,types:[:plain]*8,passages:(0...7).map { |s| [s,s+1] })
w=GameRoomPowerEmpires::World.new(map:land,starts:[0,7],deposits:{},workers:1,gold:500,wood:500)
s=GameRoomPowerEmpires::Seat.new(w,0)
make=->(kind,where=0){GameRoomPowerEmpires::World::TROOPS.key?(kind) ? w.send(:lent_unit,0,kind,where) : w.send(:create,0,kind,where)}
worker=w.instance_variable_get(:@entities).fetch(s.roster.find { |r| r[1]==:worker }.first)
s.order(:auto_repair,[worker.id],false)
foundation=w.send(:create,0,:farm,0,unfinished:true)
assert_equal(6.665,foundation.hp)
worker.plot=foundation.plot
90.times { w.send(:do_work,worker,[:build,foundation.id]) }
assert(foundation.unfinished && foundation.hp.between?(69,71))
foundation.hp-=2
90.times { w.send(:do_work,worker,[:build,foundation.id]) }
assert_equal([false,131.3],[foundation.unfinished,foundation.hp])
assert_equal([[10,10,0],0.622],w.send(:maintenance,:farm))

lab=make.call(:temple);make.call(:castle)
hud=GameRoomPowerEmpires::Controls.new(s)
hud.directory_select([lab.id])
actions=-> { hud.actions.map(&:first) }
assert_equal(:ok,s.order(:train_once,[lab.id],:priest))
before=s.summary.values_at(:gold,:wood)
assert_equal(:ok,s.order(:modified,[lab.id],[:research,:restoration,1]))
assert_equal(1,s.factory(lab.id)[:queued])
assert_equal(:priest,s.factory(lab.id)[:training])
assert_equal({},s.technologies[:researching])
assert_equal(false,s.technologies[:available].include?(:restoration))
assert(actions.call.include?(:cancel_job) && !actions.call.include?(:cancel_training))
assert_equal(:unavailable,s.order(:cancel_training,[lab.id]))
assert_equal(:ok,s.order(:cancel_job,[lab.id]))
assert_equal(before,s.summary.values_at(:gold,:wood))
assert_equal(:ok,s.order(:research,[lab.id],:restoration))
assert_equal(:ok,s.order(:train_once,[lab.id],:priest))
assert(actions.call.include?(:cancel_training) && !actions.call.include?(:cancel_job))
assert_equal(:ok,s.order(:cancel_training,[lab.id]))
80.times { w.step }
assert_equal(1,s.roster.count { |r| r[1]==:priest })
assert_equal([:restoration,480],s.technologies[:researching].fetch(lab.id))
assert_equal(:ok,s.order(:research,[lab.id],:conversion))
assert_equal(:known,s.order(:research,[lab.id],:conversion))
w.send(:kill,lab)
assert_equal({},s.technologies[:researching])
assert(s.technologies[:available].include?(:restoration) && s.technologies[:available].include?(:conversion))
assert(s.technologies[:spells].include?(:vision) && !(s.technologies[:spells]&%i[mend restore]).any?)

mill=make.call(:mill)
assert_equal(:ok,s.order(:research,[mill.id],:shafts))
assert_equal(:ok,s.order(:research,[mill.id],:longbows))
GameRoomPowerEmpires::Development::TECH[:shafts][3].times { w.step }
assert_equal(:longbows,s.technologies[:researching].fetch(mill.id).first)
assert(s.technologies[:known].include?(:shafts) && !s.technologies[:known].include?(:longbows))
GameRoomPowerEmpires::Development::TECH[:longbows][3].times { w.step }
assert(s.technologies[:known].include?(:longbows))

hall=make.call(:hall)
make.call(:barracks)
hall.hp-=19
old=hall.hp
assert_equal(:ok,s.order(:upgrade,[hall.id],:keep))
720.times { w.step;break if hall.kind==:keep }
assert_equal([:keep,old],[hall.kind,hall.hp])
fresh=make.call(:hall)
assert_equal(:ok,s.order(:upgrade,[fresh.id],:keep))
720.times { w.step;break if fresh.kind==:keep }
assert_equal(GameRoomPowerEmpires::World::BUILDINGS[:keep][3],fresh.hp)

# A priority default order on a particular foe is an attack, even with
# another unit of the same kind one step closer. Once unseen it is no target.
fighter=make.call(:infantry)
one,two=2.times.map { w.send(:lent_unit,1,:infantry,0) }
assert_equal(:ok,s.order(:contextual,[fighter.id],[0,2,2,two.id]))
assert_equal([:focus_fire,0,:infantry,two.id],fighter.order)
assert_equal(:no_target,s.order(:contextual,[fighter.id],[0,2,2,999_999]))

copter=make.call(:air_transport,0); rider=make.call(:rider,3)
assert_equal(:ok,s.order(:load,[copter.id],rider.id))
assert_equal(nil,rider.order)
400.times { w.step;break if rider.aboard }
assert_equal([copter.id,3],[rider.aboard,copter.sector])
assert_equal(:ok,s.order(:unload,[copter.id],4))
400.times { w.step;break unless rider.aboard }
assert_equal([nil,4,4],[rider.aboard,rider.sector,copter.sector])
troops=[:infantry,:infantry,:catapult,:rider].map { |k| make.call(k,4) }
troops[2].plot=copter.plot # The nearest passenger has priority, not the largest.
assert_equal(:ok,s.order(:load_all,[copter.id],4))
400.times { w.step;break if copter.order!=[:board_wait] }
aboard=troops.select { |u| u.aboard }
assert(aboard.any? { |u| u.kind==:catapult })
assert(s.roster.count { |r| r[5]==[:aboard,copter.id] }.positive?)
assert_equal(:passengers,s.order(:load,[copter.id],one.id))
w.send(:kill,copter)
assert(aboard.none? { |u| w.owned(0).any? { |k,*_| k==u.id } })

# At a ford a boat is still a boat. It cannot board from its own square,
# from the high bank, diagonally, or remotely. A destroyed garrison releases
# its soldiers; the same soldier cannot survive the loss of a vessel.
layers=[[5,false],[7,false],[5,true],[5,false],[5,false]].map { |mask,high| [mask,high,[100,100],[0,0]] }
coast=GameRoomPowerEmpires::Terrain.new(5,1,types:%i[plain ford plain plain plain],passages:[[0,1],[1,2],[2,3],[3,4]],layers:layers)
ports=GameRoomPowerEmpires::World.new(map:coast,starts:[0,4],deposits:{},workers:1)
nav=GameRoomPowerEmpires::Seat.new(ports,0)
ship=ports.send(:lent_unit,0,:boat,1)
low,ford,high,far=[0,1,2,3].map { |sq| ports.send(:lent_unit,0,:infantry,sq) }
assert_equal(:shore,nav.order(:load,[ship.id],high.id))
assert_equal(:shore,nav.order(:embark,[ford.id],ship.id))
assert_equal(:shore,nav.order(:embark,[far.id],ship.id))
assert_equal(nil,far.order)
assert_equal(:ok,nav.order(:embark,[low.id],ship.id))
400.times { ports.step;break if low.aboard }
assert_equal(ship.id,low.aboard)
assert_equal(:shore,nav.order(:unload,[ship.id],2))
assert_equal(:ok,nav.order(:unload,[ship.id],0))
4.times { ports.step }
assert_equal([nil,0],[low.aboard,low.sector])
assert_equal(:ok,nav.order(:load_all,[ship.id],0))
400.times { ports.step;break if low.aboard }
ports.send(:kill,ship)
assert(!ports.owned(0).any? { |id,*| id==low.id })
tower=ports.send(:create,0,:guard,3)
assert_equal(:shore,nav.order(:load,[tower.id],high.id))
assert_equal(:ok,nav.order(:load,[tower.id],far.id))
400.times { ports.step;break if far.aboard }
assert_equal(tower.id,far.aboard)
ports.send(:kill,tower)
assert_equal([nil,3],[far.aboard,far.sector])
assert(ports.owned(0).any? { |id,*| id==far.id })

# A passenger on a completely separate island can call an aircraft; when
# ordering the troops, as opposed to the carrier, both still try to meet.
islands=GameRoomPowerEmpires::Terrain.new(4,1,types:%i[plain sea plain plain],passages:[[2,3]])
air=GameRoomPowerEmpires::World.new(map:islands,starts:[0,3],deposits:{},workers:1)
client=GameRoomPowerEmpires::Seat.new(air,0)
plane=air.send(:lent_unit,0,:air_transport,0)
isolated=air.send(:lent_unit,0,:infantry,2)
assert_equal(:ok,client.order(:embark,[isolated.id],plane.id))
400.times { air.step; break if isolated.aboard }
assert_equal([plane.id,2],[isolated.aboard,plane.sector])

# An overcrowded sector cannot produce a 145th ground resident or bring down
# the host. The last paid order is refunded once and housing is released.
crowd=GameRoomPowerEmpires::World.new(map:land,starts:[0,7],deposits:{},workers:1,gold:50)
c=GameRoomPowerEmpires::Seat.new(crowd,0); home=c.roster.first.first
142.times { crowd.send(:create,0,:farm,0) }
balance=c.summary[:gold]
assert_equal(:ok,c.order(:train_once,[home],:worker))
40.times { crowd.step }
assert_equal([1,balance,0],[c.roster.count { |r| r[1]==:worker },c.summary[:gold],c.summary[:reserved]])
wire=GameRoomPowerEmpires::Match.new(crowd,%w[one two])
assert_equal([],wire.query('two','alerts')['notes'])
notes=wire.query('one','alerts')['notes']
assert(notes.any? { |r| r[1]==:no_launch_space })
assert_equal(:no_launch_space,GameRoomPowerEmpires::Alerts.new.ingest(notes,tick:crowd.tick).fetch(1))
puts 'Construction and repairs, mixed orders and refunds, wounded upgrades, exact targets, transport and a full square verified.'
