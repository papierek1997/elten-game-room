# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

def refuge_fixture(strategy:5)
  r=GameRoomPowerEmpires
  world=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),
    starts:[0,3],deposits:{1=>[100,0]},workers:1,gold:0,wood:0)
  seat=r::Seat.new(world,0)
  worker=world.instance_variable_get(:@owned)[0].values.find { |u| u.kind==:worker }
  bot=r::Commander.new(seat,strategy:strategy)
  chart=bot.instance_variable_get(:@chart)
  4.times do |s|
    chart.observe(s,{ground:true,water:false,air:true,high:false,
      exits:[s-1,s+1].select { |n| n.between?(0,3) }.map { |n| [n,:path,true] }},0)
  end
  [world,seat,worker,bot]
end

def plan_refuge(seat,bot)
  chart=bot.instance_variable_get(:@chart)
  units=seat.roster
  chart.begin_turn(units,0)
  turn=GameRoomPowerEmpires::Commander.const_get(:Turn).new(units:units,workers:units.select { |u| u[1]==:worker },
    economy:seat.summary,tick:0,foot: :infantry,army:[],home:0,island:chart.travelled(:land,0),visible:[0,1,2,3])
  bot.send(:assign_economy,turn)
end

# Arrival must not send a worker out of a safe home and back forever.
w,s,u,bot=refuge_fixture
s.order(:scout,[u.id],0)
plan_refuge(s,bot)
assert_equal(nil,u.order)
5.times { plan_refuge(s,bot) }
assert_equal(nil,u.order,'An idle sheltered worker resumed pointless movement')

# A valid retreat already in progress is allowed to reach its destination.
w.send(:reposition,u,1)
s.order(:scout,[u.id],0)
plan_refuge(s,bot)
assert_equal([:scout,0],u.order)
w.send(:reposition,u,0)
plan_refuge(s,bot)
assert_equal(nil,u.order)

# Known danger ahead cancels the unsafe journey, but actual danger at the
# worker's current position still triggers an ordinary peaceful retreat.
s.order(:scout,[u.id],2)
bot.instance_variable_get(:@contact_counts)[1]={infantry:2}
plan_refuge(s,bot)
assert_equal(nil,u.order)
w.send(:reposition,u,1)
plan_refuge(s,bot)
assert_equal([:scout,0],u.order)

# No new reserve is invented. A depleted job stops, and later observed work
# can immediately put a sheltered worker back into the real economy.
bot.instance_variable_get(:@contact_counts).clear
w.send(:reposition,u,0)
bot.instance_variable_get(:@deposits)[1]=[0,0]
s.order(:work,[u.id],[1,0])
plan_refuge(s,bot)
assert_equal(nil,u.order)
bot.instance_variable_get(:@deposits)[1]=[100,0]
plan_refuge(s,bot)
assert_equal(:gather,u.order&.first)
assert_equal(1,u.order[1])

# Old published journals keep the decisions included in their AI digest.
w,s,u,bot=refuge_fixture(strategy:4)
s.order(:scout,[u.id],0)
plan_refuge(s,bot)
assert_equal([:scout,1],u.order)
puts 'Worker refuge: stop at safety, finish retreats, respect known danger, resume real work and replay old decisions passed.'
