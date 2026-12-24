# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/scenarios'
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
sub=w.send(:lent_unit,0,:submarine,6)
troop=w.send(:lent_unit,0,:infantry,0)
view.goto(0)
view.directory_select([troop.id])
board=[:embark,sub.id,[troop.id]]
assert(!view.actions.include?(board),'Cannot board a submerged submarine')
view.directory_select([sub.id])
field.dispatch(:selection)
assert(words.last.include?('Submerged') && words.last.include?('0 of 12'),words.last)
find_order.call('Surface')
press.call(13)
assert_equal(:surfacing,seat.fleet_status(sub.id)[:depth])
7.times { w.step }
view.directory_select([troop.id])
assert(!view.actions.include?(board),'Cannot board before surfacing finishes')
w.step
assert(view.actions.include?(board),'No boarding order from the land side of the shore')
view.goto(6)
assert(view.actions.include?(board),'Lost boarding from the ship sector')
view.goto(0)
view.directory_select([sub.id])
field.dispatch(:selection)
assert(words.last.include?('Surfaced'),words.last)
find_order.call('Dive')
press.call(13)
assert_equal(:diving,seat.fleet_status(sub.id)[:depth])
assert(words.last.include?('Dive'),words.last)
GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>'pl'})
field.dispatch(:selection)
assert(words.last.include?('Zanurza się') && words.last.include?('Zajęte miejsca 0 z 12'),words.last)
8.times { w.step }
find_order.call('Wynurz się')
press.call(13)
8.times { w.step }
find_order.call('Zanurz się')
view.directory_select([troop.id])
find_order.call('Wejdź na pokład: Okręt podwodny')
press.call(13)
assert_equal([:embark,sub.id],troop.order)
100.times { w.step; break if troop.aboard }
assert_equal(sub.id,troop.aboard)
board=pe::OriginalBoard.new('jl7',rng:Random.new(1))
driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
w=pe::World.new(map:board.map,starts:[board.number('h3'),board.number('h13')],deposits:{},workers:1,seed:42)
seat=pe::Seat.new(w,0)
field=pe::Playfield.new(seat,announce:->(s){words<<s},objective:->{''},choose:->(*){nil},confirm:->(*){true})
view=field.instance_variable_get(:@view)
form=GameRoomUI::Form.new([field.grid],program:Object.new,quiet:true)
form.instance_variable_set(:@wait,true); driver.root=form
sub=w.send(:lent_unit,0,:submarine,board.number('h4'))
workers=8.times.map { w.send(:lent_unit,0,:worker,board.number('h3')) }
assert_equal(:ok,seat.order(:surface,[sub.id]))
8.times { w.step }
view.goto(board.number('h3'))
view.directory_select(workers.map(&:id))
find_order.call('Wejdź na pokład: Okręt podwodny')
press.call(13)
130.times { w.step; break if workers.all?(&:aboard) }
assert(workers.all? { |u| u.aboard==sub.id },'Failed to board H4 from H3')
lookout=w.send(:lent_unit,0,:destroyer,board.number('m10'))
view.directory_select([lookout.id])
view.goto(lookout.sector)
assert_equal(1,field.pan_steps(0,1,1))
view.goto(board.number('m9'))
assert_equal(1,field.pan_steps(0,-1,1))
puts 'Native A/Enter orders: research, crew, accuracy, submarine depth and capacity passed.'
