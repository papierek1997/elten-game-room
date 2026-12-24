# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(8,1,types:[:plain]*8,passages:(0...7).map { |s| [s,s+1] }),starts:[0,7],deposits:{},gold:1000,wood:1000)
seat=r::Seat.new(w,0)
ship=w.send(:lent_unit,0,:air_transport,2)
mage=w.send(:lent_unit,0,:mage,2)
enemy=w.send(:lent_unit,1,:archer,2)
enemy.plot=ship.plot;enemy.hp=10000;ship.hp=10000
w.send(:equip_unit,ship,:air_positions)
w.send(:board_rider,ship,mage)
13.times { w.step }
assert_equal(:ok,seat.order(:contextual,[ship.id],[4,0,0]))
fired=false
120.times do
  w.step
  fired||=w.take_events(0).any? { |row| row[1]==:offensive }
  break if ship.sector==4
end
assert_equal(4,ship.sector,'Transport stopped to fight instead of travelling')
assert(fired,'Equipped passengers stopped firing during default travel')
gunship=w.send(:lent_unit,0,:gunship,0)
assert_equal(:ok,seat.order(:mode_offensive,[gunship.id]))
assert_equal(:ok,seat.order(:contextual,[gunship.id],[3,0,0]))
assert_equal(:advance,gunship.order.first,'An offensive gunship received a transport movement order')

# The AI uses ordinary research and refit orders, with no free equipment.
w.send(:create,0,:mill,0)
w.send(:create,0,:forge,0)
w.send(:create,0,:workshop,0)
3.times { w.send(:lent_unit,0,:archer,0) }
old=w.send(:lent_unit,0,:air_transport,0)
w.instance_variable_get(:@known)[0][:air_hull]=true
bot=r::Commander.new(seat,difficulty: :hard,seed:1)
w.instance_variable_set(:@tick,300)
before=seat.summary[:gold]
bot.update
assert_equal(:air_hull,seat.fleet_status(old.id)[:refit]&.first,'AI ignored an idle older aircraft')
assert(seat.technologies[:researching].values.any? { |job| job.first==:shafts },'AI ignored arrow research')
160.times { w.step;bot.update }
assert(seat.fleet_status(old.id)[:equipment].include?(:air_hull),'AI deployment cancelled its refit')
assert(seat.summary[:gold]<before,'AI development did not spend resources')
puts 'Session movement: transport travel under fire, passenger attacks, gunship advance and legal AI research/refit passed.'
