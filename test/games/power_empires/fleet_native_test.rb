# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
map=pe::Terrain.new(6,2,types:[:plain]*6+[:sea]*6,passages:(0...5).map { |s| [s,s+1] })
w=pe::World.new(map:map,starts:[0,5],deposits:{},gold:500,wood:500)
yard=w.send(:create,0,:shipyard,0)
w.send(:create,0,:forge,0)
seat=pe::Seat.new(w,0)
words=[]
field=pe::Playfield.new(seat,announce:->(s){words<<s},objective:->{''},choose:->(*){nil},confirm:->(*){true})
view=field.instance_variable_get(:@view)
driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
form=GameRoomUI::Form.new([field.grid],program:Object.new,quiet:true)
form.instance_variable_set(:@wait,true); driver.root=form
press=->(*keys) { driver.keys=[keys,[]]; 2.times { driver.tick(form);form.update } }
find_order=->(label) do
  100.times { press.call(65); break if words.last.start_with?(label) }
  assert(words.last.start_with?(label),"Order not reached: #{label}: #{words.last}")
end
assert_equal(:ok,seat.order(:research,[yard.id],:hull))
80.times { w.step }
view.directory_select([yard.id])
find_order.call('Pause research')
press.call(13)
assert_equal(:hull,seat.factory(yard.id)[:paused_research])
assert(words.last.include?('Pause research'),'Pause was not confirmed')
field.dispatch(:selection)
assert(words.last.include?('Research paused'),'Paused research was not announced')
find_order.call('Resume research')
press.call(13)
assert_equal(nil,seat.factory(yard.id)[:paused_research])
assert_equal(:hull,seat.factory(yard.id)[:research])

ship=w.send(:lent_unit,0,:air_transport,0)
w.send(:equip_unit,ship,:air_positions)
view.directory_select([ship.id])
find_order.call('Change crew mode: Archers only')
press.call(13)
assert_equal(:archers,seat.fleet_status(ship.id)[:mode])
assert(words.last.include?('Archers only'),'Crew change was not confirmed')
field.dispatch(:selection)
assert(words.last.include?('Risk of missing: 50 percent'),'Accuracy risk was omitted')
puts 'Native A/Enter orders: pause/resume, retained research, crew switch and spoken accuracy risk passed.'
