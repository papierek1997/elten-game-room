# frozen_string_literal: true
require_relative '../../support/power_empires_player'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
[36,24,18,14,12,12].each_with_index { |limit,i| assert_equal(limit,r::MagicRules.recall_limit(20,0,i+1)) }
assert_equal(18,r::MagicRules.recall_limit(20,0,42),'Diagonal distance uses the straight line, rounded up')

m=r::Campaign.open(9,seed:47); p=PowerEmpiresPlayer.new(m.world)
mage=p.ids(:mage).first
assert_equal(:ok,m.journal.controller.order(:cast,[mage],[:recall,p.square('A1')]))
assert_equal(36,p.rows(:infantry).count { |u| u[2]==p.square('B1') })
copy=r::Campaign.open(9,seed:47)
copy.journal.load(m.journal.snapshot)
100.times { break if copy.journal.advance }
assert(!copy.journal.loading?)
assert_equal(m.world.roster(0),copy.world.roster(0))

# Historical journals continue with their original unlimited spell.
legacy=r::Campaign.open(9,seed:47)
legacy.world.legacy_magic_rules!
assert_equal(:ok,legacy.journal.controller.order(:cast,[mage],[:recall,p.square('A1')]))
snapshot=legacy.journal.snapshot.merge('format'=>7)
copy=r::Campaign.open(9,seed:47); copy.journal.load(snapshot)
100.times { break if copy.journal.advance }
assert_equal(130,copy.world.roster(0).count { |u| u[1]==:infantry && u[2]==p.square('B1') })

w=r::World.new(map:r::Terrain.new(8,1,types:[:plain]*8,passages:(0...7).map { |i| [i,i+1] }),
  starts:[0,7],deposits:{},workers:1)
seat=r::Seat.new(w,0)
w.send(:share_tech,0,:recall)
casters=2.times.map { w.send(:lent_unit,0,:mage,0) }
plane=w.send(:lent_unit,0,:air_transport,2)
passengers=4.times.map { w.send(:lent_unit,0,:mage,2) }
passengers.each { |u| w.send(:board_rider,plane,u) }
assert_equal(:no_target,seat.order(:cast,[casters.first.id],[:recall,2]),'Area Recall must not take loaded transports')
casters.first.mana=199
assert_equal(:mana,seat.order(:cast,[casters.first.id],[:recall,2,:air_transport,plane.id]))
assert_equal(2,plane.sector)
casters.first.mana=200
assert_equal(:no_target,seat.order(:cast,[casters.first.id],[:recall,2,:infantry,plane.id]),'Typed target must match its actual transport')
assert_equal(:ok,seat.order(:cast,casters.map(&:id),[:recall,2,:air_transport,plane.id]))
assert_equal(0,plane.sector)
assert_equal([0,200],casters.map { |u| w.send(:available_mana,u) },'Only one caster pays for one transport')
assert_equal(4,w.instance_variable_get(:@passengers).fetch(plane.id).size)
assert(passengers.all? { |u| u.aboard==plane.id })
puts 'Recall: distance limits, legacy replay, loaded-transport isolation, full mana cost and group casting passed.'
