# frozen_string_literal: true
require_relative '../../../lib/power_empires/mission_journal'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
setup=-> do
  w=r::World.new(map:r::Terrain.new(8,1,types:[:plain]*8,passages:(0...7).map { |i| [i,i+1] }),
    starts:[0,7],public_seats:1,deposits:{},gold:500,wood:500,workers:1,seed:47)
  temple=w.send(:create,0,:temple,0)
  w.send(:create,0,:tower,0)
  mage=w.send(:lent_unit,0,:mage,0)
  priest=w.send(:lent_unit,0,:priest,0)
  soldier=w.send(:lent_unit,0,:infantry,0)
  [w,r::MissionJournal.new(w,'magic-replay',47),temple,mage,priest,soldier]
end
w,j,temple,mage,priest,soldier=setup.call
worker=w.roster(0).find { |u| u[1]==:worker }.first
assert_equal(:ok,j.controller.order(:research,[temple.id],:magic_protection))
assert_equal(:ok,j.controller.order(:build,[worker],[:rune_circle,0]))
600.times { w.step }
circle=w.roster(0).find { |u| u[1]==:rune_circle }
assert(circle && !circle[4],'Circle did not finish under supervision')
assert(w.spell_available?(0,:magic_protection))
assert_equal(:ok,j.controller.order(:cast,[priest.id],[:magic_protection,0]))
assert_equal(:ok,j.controller.order(:load,[circle.first],mage.id))
12.times { w.step }
copy,replay,*_=setup.call
replay.load(JSON.parse(JSON.generate(j.snapshot)))
1000.times { break if replay.advance(budget:3) }
assert(!replay.loading?)
projection=->(world) { [world.summary(0),world.roster(0),world.unit_mana(0,priest.id),
  world.unit_mana(0,mage.id),world.send(:magic_protection,world.instance_variable_get(:@entities)[soldier.id])] }
assert_equal(projection.call(w),projection.call(copy))
[j,replay].each { |log| assert_equal(:ok,log.controller.order(:unload,[circle.first],0)) }
assert_equal([0,200],w.unit_mana(0,mage.id))
100.times { w.step;copy.step }
assert_equal(projection.call(w),projection.call(copy))
assert_equal(0,w.send(:magic_protection,soldier))
puts 'Magic journal: paid research, supervised circle, priest shield, garrison aura, zero exit mana and expiry replay deterministically.'
