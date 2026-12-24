# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),starts:[0,3],
  deposits:{},workers:1,gold:1000,wood:1000)
seat=r::Seat.new(w,0)
said=[];menus=[];answers=[];warnings=[];accepted=false;on_choose=nil
field=r::Playfield.new(seat,announce:->(s){said<<s},objective:->{''},
  choose:->(title,labels){menus<<[title,labels];on_choose&.call(title,labels);answers.shift},
  confirm:->(text){warnings<<text;accepted})
view=field.instance_variable_get(:@view)
driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
form=GameRoomUI::Form.new([field.grid],program:Object.new,quiet:true)
form.instance_variable_set(:@wait,true);driver.root=form
press=->(*keys){driver.keys=[keys,[]];2.times {driver.tick(form);form.update}}
find_order=->(label) do
  100.times {press.call(65);break if said.last.start_with?(label)}
  assert(said.last.start_with?(label),"Order not reached: #{label}: #{said.last}")
end

ships=2.times.map {w.send(:lent_unit,0,:air_transport,0)}
passengers=ships.map do |ship|
  w.send(:equip_unit,ship,:air_positions)
  3.times.map do
    unit=w.send(:lent_unit,0,:archer,0)
    w.send(:board_rider,ship,unit)
    unit
  end
end
12.times {w.step}
view.directory_select([ships[0].id])
options=field.send(:order_options)
assert_equal(1,options.count {|c| c.first==:deck_crew})
assert(options.none? {|c| c.first==:deck_assign},'Individual assignments clutter the primary menu')
find_order.call('Firing-position crew')
answers.concat([0,0])
before=seat.fleet_status(ships[0].id)[:slots]
press.call(13)
assert_equal(2,menus.size,'A single transport should open position then passenger')
assert(menus[0][1].all? {|label| label.start_with?('Position ')},'Position list has unclear labels')
assert_equal(passengers[0][2].id,seat.fleet_status(ships[0].id)[:slots][0][0])
assert_equal(before[1],seat.fleet_status(ships[0].id)[:slots][1],'Second position was interrupted')
assert_equal(12,seat.fleet_status(ships[0].id)[:slots][0][1],'Replacement lost its three-second delay')

# Repeat reopens the compact chooser, and Escape sends no assignment.
field.dispatch(:repeat_order)
assert_equal('Firing-position crew',said.last)
answers<<nil
before=seat.fleet_status(ships[0].id)[:slots]
press.call(13)
assert_equal(before,seat.fleet_status(ships[0].id)[:slots])

# In a group, choose one transport explicitly. Other ships remain unchanged.
view.directory_select(ships.map(&:id));menus.clear
find_order.call('Firing-position crew');answers.concat([1,1,0])
press.call(13)
assert_equal(3,menus.size)
assert_equal(2,menus[0][1].size)
assert_equal(before,seat.fleet_status(ships[0].id)[:slots])
assert_equal(passengers[1][2].id,seat.fleet_status(ships[1].id)[:slots][1][0])

# The selected passenger can disappear while a native dialog is open.
view.directory_select([ships[0].id]);find_order.call('Firing-position crew')
spare=passengers[0][0]
on_choose=->(title,_) {w.send(:kill,spare) if title=='Position 1'}
answers.concat([0,0]);press.call(13)
assert_equal(before,seat.fleet_status(ships[0].id)[:slots],'A stale choice silently replaced another passenger')
assert_equal('That order is no longer available.',said.last)
on_choose=nil

# Wall warning precedes payment, applies once to a group, and also to repeat.
w.send(:create,0,:keep,0)
earthworks=2.times.map {w.send(:create,0,:earthwork,0)}
view.directory_select(earthworks.map(&:id));find_order.call('Upgrade to Wall')
funds=seat.summary.values_at(:gold,:wood)
press.call(13)
assert_equal(['The wall will also block passage for your troops.'],warnings)
assert_equal(funds,seat.summary.values_at(:gold,:wood))
assert(earthworks.all? {|u| seat.roster.find { |row| row[0]==u.id }[5].nil?},'Declined warning started an upgrade')
accepted=true;find_order.call('Upgrade to Wall');press.call(13)
assert_equal(2,warnings.size)
assert(earthworks.all? {|u| seat.roster.find { |row| row[0]==u.id }[5].first==:upgrade},'Accepted warning did not upgrade both earthworks')
third=w.send(:create,0,:earthwork,0);view.directory_select([third.id])
accepted=false;field.dispatch(:repeat_now)
assert_equal(3,warnings.size,'Repeat bypassed the wall warning')
assert_equal(nil,seat.roster.find { |row| row[0]==third.id }[5])

# All locked plan types announce buildings/research before resources.
[:worker,:hall,:forge].each do |producer|
  plans=w.tree.plans(producer).select {|plan| !plan[3].empty?}
  assert(!plans.empty?,"Fixture has no requirements for #{producer}")
  plans.each do |plan|
    text=field.send(:plan_details,plan,unavailable:false)
    assert(text.include?('Requires:') && text.include?('Gold:'),text)
  end
end
{forge:[:hall],stables:[:keep],earthwork:[:hall],wall:[:keep],massive_wall:[:castle],gate:[],massive_gate:[:hall]}.each do |kind,required|
  assert_equal(required,w.tree.list(kind,'requirements'),"Incorrect requirement for #{kind}")
end
{forge: :incendiary,wall: :massive_wall}.each do |building,locked|
  unit=w.send(:create,0,building,0)
  view.directory_select([unit.id])
  plan=field.send(:unavailable_plans,view.actions).find { |entry| entry[1][1]==locked }
  assert(plan,"#{building} omitted the locked #{locked} order")
  text=field.send(:plan_details,plan[1])
  assert(text.index('Requires:')<text.index('Gold:'),text)
end
# A reinforced transport is damaged at 44/45 even though its base hull has only 30 HP.
w.send(:share_tech,0,:air_hull)
transport=w.send(:lent_unit,0,:air_transport,0)
worker=seat.roster.find { |row| row[1]==:worker }.first
view.goto(0);view.directory_select([worker])
repair=[:repair,transport.id,[worker]]
target=[:own,transport.id]
assert_equal(45,w.send(:maximum_health,transport))
assert(!view.actions.include?(repair),'A fully repaired transport must not offer a repair')
assert(!field.send(:objects_here,useful:true).any? { |id,_| id==target },'A healthy transport is not a useful repair target')
transport.hp-=1
assert(view.actions.include?(repair),'Worker omitted a damaged reinforced transport')
assert(field.send(:objects_here,useful:true).any? { |id,_| id==target },'Useful targets omitted a damaged reinforced transport')
assert_equal(:ok,view.execute(repair))
puts 'Native fleet menu: crew, wall warnings, plans and reinforced repair targets passed.'
