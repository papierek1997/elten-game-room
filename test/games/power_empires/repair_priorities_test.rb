# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
R=GameRoomPowerEmpires
def fixture
  w=R::World.new(map:R::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),
    starts:[0,3],deposits:{},workers:3,gold:100,wood:100,objective:->(*) { nil })
  s=R::Seat.new(w,0)
  workers=s.roster.select { |r| r[1]==:worker }.map { |r| w.instance_variable_get(:@entities).fetch(r[0]) }
  sites=3.times.map { w.send(:create,0,:farm,0) }
  workers.each { |u| u.auto_gather=false; u.plot=R::Terrain::CENTER }
  sites.each { |v| v.plot=R::Terrain::CENTER; v.hp=R::World::BUILDINGS[:farm][3]*0.8 }
  sites.first.hp=R::World::BUILDINGS[:farm][3]*0.6
  [w,s,workers,sites]
end
def target(w,u); w.instance_variable_get(:@automatic_repairs)[u.id]&.first; end
def damaged(v,ratio); v.hp=R::World::BUILDINGS.fetch(v.kind)[3]*ratio; end

# Spontaneous repair interrupts a healthy job for an emergency and divides
# workers between two emergencies. It does not oscillate after the split.
w,s,workers,sites=fixture
4.times { w.step }
assert(workers.all? { |u| target(w,u)==sites.first.id })
damaged(sites[1],0.15); damaged(sites[2],0.20)
4.times { w.step }
counts=workers.map { |u| target(w,u) }.tally
assert(counts[sites[1].id].to_i>0 && counts[sites[2].id].to_i>0,counts.inspect)
assert(!counts.key?(sites.first.id))
assigned=workers.map { |u| target(w,u) }
4.times { w.step }; assert_equal(assigned,workers.map { |u| target(w,u) })

# Rescue remains active above 30%, until 50%. Once safe, finish the other
# rescue before returning to ordinary repairs, which then run to completion.
w,s,workers,sites=fixture
workers.drop(1).each { |u| s.order(:auto_repair,[u.id],false) }
u=workers.first; damaged(sites[1],0.2)
4.times { w.step }; assert_equal(sites[1].id,target(w,u))
damaged(sites[1],0.4); damaged(sites[2],0.35)
4.times { w.step }; assert_equal(sites[1].id,target(w,u),'A rescued building was abandoned at 30%')
damaged(sites[2],0.1)
4.times { w.step }; assert_equal(sites[2].id,target(w,u))
damaged(sites[2],0.6)
4.times { w.step }; assert_equal(sites[1].id,target(w,u),'An interrupted rescue was forgotten')
damaged(sites[1],0.65)
4.times { w.step }; assert_equal(sites[1].id,target(w,u),'Ordinary repair did not stay with its target')
damaged(sites[1],1)
4.times { w.step }; assert_equal(sites.first.id,target(w,u),'Next ordinary repair ignored damage percentage')

# An explicit target, even the same target previously chosen automatically,
# stays binding when another building is critical. Turning automation off
# stops only an automatically assigned repair, not a manual command.
w,s,workers,sites=fixture; u=workers.first
4.times { w.step }; s.order(:repair,[u.id],sites.first.id)
damaged(sites[1],0.1); 8.times { w.step }
assert_equal([:repair,sites.first.id],u.order); assert(target(w,u).nil?)
s.order(:auto_repair,[u.id],false); assert_equal([:repair,sites.first.id],u.order)
v=workers[1]; s.order(:auto_repair,[v.id],false); assert_equal(nil,v.order)

# Explicit all-building repair and the sector's standing work order use the
# same priorities; ordinary manual build and resource orders are not seized.
[:repair_all,:tend].each do |action|
  w,s,workers,sites=fixture
  workers.each { |u| s.order(:auto_repair,[u.id],false) }
  u=workers.first
  s.order(action,[u.id],action==:tend ? 0 : nil)
  4.times { w.step }; damaged(sites[1],0.1)
  4.times { w.step }; assert_equal(sites[1].id,target(w,u),action.to_s)
  s.order(:move,[u.id],1)
  assert_equal(nil,target(w,u))
end

# Proportions, not raw hit points: a more durable but nearly destroyed hall
# takes priority over a farm with fewer missing health points.
w,s,workers,sites=fixture; hall=w.instance_variable_get(:@entities).fetch(s.roster.first.first)
damaged(hall,0.1); damaged(sites.first,0.29)
s.order(:repair_all,[workers.first.id]); assert_equal(hall.id,target(w,workers.first))
w.send(:kill,workers.first)
assert(!w.instance_variable_get(:@automatic_repairs).key?(workers.first.id))
assert(w.instance_variable_get(:@repair_crews).values.none? { |crew| crew.key?(workers.first.id) })
puts 'Automatic repair emergencies, 30/50 hysteresis, crew distribution, explicit targets and cleanup verified.'
