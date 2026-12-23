# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires

# A converted foundation was paid for by its original builder. Cancelling
# it must not hand those materials to the converting player.
w=r::World.new(map:r::Terrain.new(7,1,types:[:plain]*7,passages:(0...6).map { |i| [i,i+1] },sector_width:24),
  starts:[0,3,6],deposits:{},workers:1,seed:4,objective:->(*) {nil})
w.instance_variable_get(:@known)[0][:conversion]=true
site=w.send(:create,1,:farm,2,unfinished:true)
priest=w.send(:lent_unit,0,:priest,2); priest.plot=site.plot; priest.mana=200
seat=r::Seat.new(w,0)
assert_equal(:ok,seat.order(:cast,[priest.id],[:conversion,2,:farm,site.id]))
90.times { w.step }
assert_equal(0,site.seat,'Foundation was not converted')
assert(site.unfinished)
bank=w.instance_variable_get(:@economies)[0]
before=[bank.gold,bank.wood]
assert_equal(:ok,seat.order(:cancel_job,[site.id]))
assert_equal(before,[bank.gold,bank.wood],'Cancelling a converted foundation refunded its cost')

# Own foundations are still refunded in full.
own=w.send(:create,0,:farm,0,unfinished:true)
before=[bank.gold,bank.wood]
assert_equal(:ok,seat.order(:cancel_job,[own.id]))
assert_equal(before.zip(r::World::BUILDINGS.fetch(:farm).first(2)).map(&:sum),[bank.gold,bank.wood])

# A mounted tower raises the building's maximum health. Automatic repairs
# must use that maximum, as explicit repairs already do.
w=r::World.new(map:r::Terrain.new(3,1,types:[:plain]*3,passages:(0...2).map { |i| [i,i+1] }),
  starts:[0,2],deposits:{},workers:1,seed:4)
keep=w.send(:create,0,:keep,0)
tower=w.send(:create,0,:guard,0)
w.send(:kill,tower,cancelled:true,silent:true)
keep.hp+=tower.hp; (w.instance_variable_get(:@mounted)[keep.id]||=[])<<tower
max=w.send(:maximum_health,keep)
assert(max>r::World::BUILDINGS.fetch(:keep)[3])
keep.hp=max-20
assert(w.repair_condition(0,keep.id),'Repair condition ignored the mounted tower')
worker=w.instance_variable_get(:@owned)[0].values.find { |u| u.kind==:worker }
assert_equal(:ok,r::Seat.new(w,0).order(:repair_all,[worker.id]),'Repair all ignored the mounted tower')
puts 'Converted foundations are not refunded to the converter; mounted towers count in repairs.'
