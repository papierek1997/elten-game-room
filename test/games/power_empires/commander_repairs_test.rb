# frozen_string_literal: true
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires

def repair_base(level,workers:1,bank:1,sector:0,connected:true,barracks:true)
  r=GameRoomPowerEmpires
  paths=(0...7).map { |s| [s,s+1] }
  paths.shift unless connected
  world=r::World.new(map:r::Terrain.new(8,1,types:[:plain]*8,passages:paths),
    starts:[0,7],deposits:{0=>[200,200],7=>[20,20]},workers:workers,gold:bank,wood:bank)
  site=world.send(:create,0,:farm,sector)
  site.hp-=10
  world.send(:create,0,:barracks,0) if barracks
  seat=r::Seat.new(world,0)
  bot=r::Commander.new(seat,difficulty:level,seed:19)
  [world,seat,bot,site]
end

%i[easy normal hard].each do |level|
  [1,2].each do |count|
    w,seat,bot,site=repair_base(level,workers:count,bank:8,barracks:false)
    bot.update
    assert_equal(1,seat.roster.count { |row| row[5]==[:repair,site.id] })
    assert_equal(nil,w.repair_condition(1,site.id),'Another player could inspect the damaged building')
    180.times { w.step;bot.update }
    assert_equal(w.maximum_health(site),site.hp,"#{level}: funded crew failed to repair")
    assert(seat.roster.any? { |u| u[5]&.first==:gather },'Repaired building retained its crew')
  end

  # With very low reserves, the first worker keeps the economy alive.
  w,seat,bot,site=repair_base(level,workers:1,bank:3)
  bot.update
  assert(seat.roster.any? { |u| u[5]&.first==:gather },'Maintenance stopped the last miner')
  240.times { w.step;bot.update }
  assert(seat.roster.count { |u| u[1]==:worker }>1,'No replacement hired')
  assert_equal(w.maximum_health(site),site.hp,'Postponed repair never resumed')

  # A visible archer at a remote building cancels a repair in progress.
  w,seat,bot,site=repair_base(level,workers:4,bank:3,sector:1)
  bot.update
  assert(seat.roster.any? { |row| row[5]==[:repair,site.id] })
  enemy=w.send(:lent_unit,1,:archer,1)
  enemy.plot=site.plot
  enemy.order=[:hold]
  32.times { w.step;bot.update }
  assert(!seat.roster.any? { |row| row[5]==[:repair,site.id] },'Workers sent into known danger')
  w.send(:kill,enemy)
  200.times { w.step;bot.update }
  assert_equal(w.maximum_health(site),site.hp,"#{level}: repairs did not resume")
end

# Four gold reserved for recovery cannot also pay for a repair.
w,seat,bot,site=repair_base(:easy,workers:2,bank:4,barracks:false)
bot.update
assert(seat.roster.none? { |u| u[5]&.first==:repair })
assert_equal(4,seat.summary[:gold])
w.instance_variable_get(:@economies).first.deposit(1,0)
24.times { w.step;bot.update }
assert(seat.roster.any? { |u| u[5]==[:repair,site.id] })

# A shared fractional balance pays for one crew, not both in parallel.
w,seat,bot,site=repair_base(:normal,workers:4,bank:1)
other=w.send(:create,0,:farm,0)
other.hp-=10
assert(w.instance_variable_get(:@economies).first.spend_parts([850,850,0]))
assert(seat.repairs_funded?([site.id],[0,0],14))
assert(!seat.repairs_funded?([site.id,other.id],[0,0],14))
bot.update
assert_equal(1,seat.roster.count { |u| u[5]&.first==:repair })

# Repair priorities apply to specific sites, even below one point of damage.
w,seat,bot,site=repair_base(:normal,workers:4,bank:3)
site.hp=w.maximum_health(site)*0.20
other=w.send(:create,0,:farm,0)
other.hp=w.maximum_health(other)*0.12
minor=w.send(:create,0,:farm,0)
minor.hp-=0.05
bot.update
assert_equal([site.id,other.id].sort,seat.roster.filter_map { |u| u[5][1] if u[5]&.first==:repair }.sort)
assert(seat.repair_condition(minor.id),'Rounding masked fractional damage')

# No order without materials, no stale order once funding runs out.
w,seat,bot,site=repair_base(:normal,workers:3,bank:0)
bot.update
assert(!seat.roster.any? { |u| u[5]&.first==:repair })
w.instance_variable_get(:@economies).first.deposit(1,1)
24.times { w.step;bot.update }
assert(seat.roster.any? { |u| u[5]==[:repair,site.id] })
site.hp=1
160.times { w.step;bot.update }
assert(seat.roster.count { |u| u[5]&.first==:gather }>=2,'Repairs starved gathering')

w,seat,bot,site=repair_base(:normal,workers:3,sector:1,connected:false)
bot.update
assert(!seat.roster.any? { |u| u[5]&.first==:repair },'Unreachable repair accepted')

# Use the table command path on the real quarry with its single worker.
m=r::HostedMatch.new(match_id:'repair',layout: :jl4,seed:19,accounts:%w[A B],owner:'A',bots:{1=>:normal})
farm=m.world.instance_variable_get(:@owned)[1].values.find { |u| u.kind==:farm }
farm.hp-=0.05
m.step
assert(m.world.roster(1).any? { |u| u[5]==[:repair,farm.id] },'Table rejected the repair order')
80.times { m.step }
assert_equal(m.world.maximum_health(farm),farm.hp)
puts 'Commander repairs: staffing, funding, risk, travel, rescue and table orders passed.'
