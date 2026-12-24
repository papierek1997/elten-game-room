# frozen_string_literal: true
require_relative '../../../lib/power_empires/mission_journal'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
fixture=-> do
  map=pe::Terrain.new(8,2,types:[:plain]*8+[:sea]*8,passages:(0...7).map { |s| [s,s+1] })
  w=pe::World.new(map:map,starts:[0,7],public_seats:1,deposits:{},gold:500,wood:500,seed:812)
  yard=w.send(:create,0,:shipyard,0); w.send(:create,0,:forge,0)
  5.times { w.send(:create,0,:farm,0) }
  boat=w.send(:lent_unit,0,:boat,8)
  air=w.send(:lent_unit,0,:air_transport,0)
  mage=w.send(:lent_unit,0,:mage,0)
  w.send(:board_rider,air,mage); w.send(:equip_unit,air,:air_positions)
  w.send(:share_tech,0,:storm)
  [w,pe::MissionJournal.new(w,'fleet-test',812),yard.id,boat.id,air.id]
end
w,j,yard,boat,air=fixture.call
assert_equal(:ok,j.controller.order(:research,[yard],:hull))
60.times { w.step }
assert_equal(:ok,j.controller.order(:pause_research,[yard]))
assert_equal(:ok,j.controller.order(:train_once,[yard],:boat))
assert_equal(:ok,j.controller.order(:deck_mode,[air],:archers))
assert_equal(:ok,j.controller.order(:deck_cast,[air],[:storm,1,pe::Terrain::CENTER]))
20.times { w.step }
snapshot=JSON.parse(JSON.generate(j.snapshot))
copy,replay,*_=fixture.call
old=snapshot.merge('format'=>1)
assert_raises(pe::MissionJournal::Invalid) { replay.load(old) }
assert_raises(pe::MissionJournal::Invalid) { replay.load(snapshot.merge('format'=>4)) }
replay.load(snapshot)
1000.times { break if replay.advance(budget:3) }
assert(!replay.loading?)
projection=->(world) { [world.summary(0),world.roster(0),world.factory(0,yard),world.fleet_status(0,air),world.fleet_status(0,boat)] }
assert_equal(projection.call(w),projection.call(copy))
[j,replay].each { |log| assert_equal(:ok,log.controller.order(:resume_research,[yard])) }
600.times { w.step;copy.step }
[j,replay].each { |log| assert_equal(:ok,log.controller.order(:refit,[boat],:hull)) }
60.times { w.step;copy.step }
assert_equal(projection.call(w),projection.call(copy))
assert_equal([:hull],w.fleet_status(0,boat)[:equipment])
assert_equal(w.take_events(0).last,copy.take_events(0).last)
puts 'Fleet replay: paused research, active cast, crew mode, future production/refit and obsolete-save rejection passed.'
