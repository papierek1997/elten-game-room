# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires

def development_world
  r=GameRoomPowerEmpires
  world=r::World.new(map:r::Terrain.new(8,1,types:[:plain]*8,passages:(0...7).map { |s| [s,s+1] }),
    starts:[0,7],deposits:{0=>[2000,2000],7=>[2000,2000]},workers:5,gold:8,wood:200)
  %i[farm farm farm barracks mill].each { |k| world.send(:create,0,k,0) }
  3.times { world.send(:lent_unit,0,:archer,0) }
  world
end

# Real gatherers fund an actual research job while military autorecruitment
# competes for the same gold. Paid recruits must complete, not be cancelled.
w=development_world;seat=r::Seat.new(w,0)
bot=r::Commander.new(seat,difficulty: :hard,seed:42)
barracks=seat.roster.find { |u| u[1]==:barracks }.first
assert_equal(:ok,seat.order(:train,[barracks],:infantry))
paid=seat.factory(barracks)[:training]
assert(paid,'Fixture needs an already paid recruit')
bot.update
assert_equal(nil,seat.factory(barracks)[:repeat],'Bot kept spending its research reserve')
assert_equal(paid,seat.factory(barracks)[:training],'Saving cancelled a paid recruit')
researched=nil
2400.times do
  bot.update;w.step
  if seat.technologies[:known].include?(:shafts)
    researched=w.tick;break
  end
end
assert(researched,"AI never completed arrow research: #{seat.summary}, #{seat.technologies}")
assert(seat.roster.any? { |u| u[1]==:infantry },'Paid recruitment was lost')

# Only actually seen fortifications can change development priorities.
w=development_world;seat=r::Seat.new(w,0)
fort=w.send(:create,1,:guard,5)
bot=r::Commander.new(seat,difficulty: :hard,seed:42)
bot.update
assert(!bot.instance_variable_get(:@enemy).key?(5),'AI knew a fortification in the fog')
16.times { w.step }
(1..5).each { |s| w.send(:lent_unit,0,:archer,s) }
w.step;bot.update
assert(bot.instance_variable_get(:@enemy).dig(5,5).to_i>0,'Seen fortification did not enter the bot view')
goal=bot.instance_variable_get(:@development_goal)
assert(goal&.first==[:build,:forge] || seat.roster.any? { |u| u[1]==:forge || u[5]&.first==:build && u[5][2]==:forge },'Fortification did not trigger a siege route')

# An enemy in the home sector releases the reserve for emergency recruitment.
16.times { w.step }
intruder=w.send(:lent_unit,1,:infantry,0)
intruder.plot=r::Terrain.point(45,45)
w.step;bot.update
assert(bot.instance_variable_get(:@enemy).key?(0),'Fixture lost its invader before planning')
assert(seat.factory(seat.roster.find { |u| u[1]==:barracks }.first)[:repeat],
  'Saving prevented emergency defence')
puts "Commander development: research completed at tick #{researched}; paid recruits, fog boundary, siege investment and emergency defence passed."
