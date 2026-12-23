# encoding: UTF-8
require_relative '../../support/duck_challenge_native'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/scenarios'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
m=pe::OriginalBoard.new('jl4',rng:Random.new(1)).map
w=pe::World.new(map:m,starts:[9,11],deposits:{},workers:1)
castle=w.send(:create,0,:castle,1,plot:m.plots[1].last)
a=w.send(:lent_unit,1,:catapult,2)
a.plot=pe::Terrain.point(50,50)
free=w.send(:lent_unit,1,:catapult,2)
other=w.send(:lent_unit,1,:catapult,11)
assigned=w.send(:lent_unit,1,:catapult,2)
assigned.order=[:hold]
ship=w.send(:lent_unit,1,:air_transport,2)
rider=w.send(:lent_unit,1,:catapult,2)
w.send(:board_rider,ship,rider)
seat=pe::Seat.new(w,1)
spoken=[]
field=pe::Playfield.new(seat,announce:->(s){spoken<<s},choose:->(*){},objective:->{''},confirm:->(*){true})
view=field.instance_variable_get(:@view)
driver=DuckChallengeNativeDriver.new
form=GameRoomUI::Form.new([field.grid],quiet:true)
tap=lambda do |key,modifiers=[]|
  driver.frame(form,[])
  driver.frame(form,driver.tap(key,modifiers:modifiers))
end
view.directory_select([a.id])
view.goto(1)
view.object=[1,[:entity,castle.id,0,:castle]]
60.times do
  tap.call(65)
  break if field.instance_variable_get(:@chosen_order)&.first==:siege
end
assert_equal(:siege,field.instance_variable_get(:@chosen_order)&.first)
assert(spoken.last.include?('Siege'),spoken.last)
tap.call(13)
assert_equal([:siege,1,:castle,castle.id],a.order&.first(4))
ids=-> {view.selection.map(&:first).sort}
view.goto(2)
tap.call(74,[18])
assert_equal([free.id],ids.call)
tap.call(74,[17,18])
assert_equal([free.id,other.id],ids.call)
32.times { w.step }
view.goto(2)
tap.call(74,[18])
assert_equal([free.id],ids.call)
tap.call(74)
assert_equal([a.id,free.id,assigned.id],ids.call)
tap.call(74,[17])
assert_equal([a.id,free.id,other.id,assigned.id],ids.call)
assert_equal(:siege,a.order.first)
seat.order(:stop,[a.id])
15.times { w.step }
tap.call(74,[17,18])
assert_equal([free.id,other.id],ids.call)
w.step
tap.call(74,[17,18])
assert_equal([a.id,free.id,other.id],ids.call)
seat.order(:hold,[a.id,free.id,other.id])
tap.call(74,[17,18])
assert(ids.call.empty?,'No matching catapults should clear the old selection')
assert_equal('No idle catapults.',spoken.last)
# Map coordinates are flipped on original boards, unlike generated maps.
original=pe::World.new(**pe::Scenarios.original('jl4',2,seed:1))
display=pe::Playfield.new(pe::Seat.new(original,0),announce:->(*){},choose:->(*){},objective:->{''},confirm:->(*){true})
expected={
  'en'=>'Siege. Castle 1, B4. Under fire from C4.',
  'pl'=>'Oblężenie. Zamek 1, B4. Ostrzał z C4.',
  'cs'=>'Obléhání. Hrad 1, B4. Palba ze sektoru C4.',
  'es'=>'Asedio. Castillo 1, B4. Disparos desde C4.',
  'ru'=>'Осада. Замок 1, B4. Обстрел из сектора C4.'
}
expected.each do |language,text|
  GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>language})
  assert_equal(text,display.send(:alert_text,[32,:siege_alert,1,[:castle,1,2],1,true]))
end
puts 'Siege controls: A/Enter, J, Ctrl+J, Alt+J, Ctrl+Alt+J, garrison and packing exclusions passed.'
