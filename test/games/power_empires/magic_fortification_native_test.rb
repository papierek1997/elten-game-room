# frozen_string_literal: true
require_relative '../../support/duck_challenge_native'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),
  starts:[0,3],deposits:{},workers:1,gold:1000,wood:1000)
seat=r::Seat.new(w,0)
said=[]
field=r::Playfield.new(seat,announce:->(s){said<<s},choose:->(*){nil},objective:->{''},confirm:->(*){true})
view=field.instance_variable_get(:@view)
circle=w.send(:create,0,:rune_circle,0)
mage=w.send(:lent_unit,0,:mage,0); mage.plot=circle.plot
near=w.send(:create,0,:watchpost,0)
far=w.send(:create,0,:watchpost,1)
w.send(:create,0,:forge,0); w.send(:create,0,:mill,0)
infantry=w.send(:lent_unit,0,:infantry,0); infantry.plot=near.plot
worker=seat.roster.find { |r| r[1]==:worker }
# Keep the worker away from the posts so the nearest infantry enters first.
w.instance_variable_get(:@entities)[worker[0]].plot=0
driver=DuckChallengeNativeDriver.new
form=GameRoomUI::Form.new([field.grid],quiet:true)
press=->(key){ driver.frame(form,[]); driver.frame(form,driver.tap(key)) }
20.times { press.call(87); break if field.instance_variable_get(:@fortifications_pending) }
assert(field.instance_variable_get(:@fortifications_pending),'W did not select Fortifications')
assert(said.last.include?('Posts: 0 of'),'Missing group occupancy')
press.call(65)
assert_equal(:load_all,field.instance_variable_get(:@chosen_order).first)
press.call(13)
8.times { w.step }
assert_equal(1,w.instance_variable_get(:@passengers).fetch(circle.id).size)
assert_equal(mage.id,w.instance_variable_get(:@passengers).fetch(circle.id).keys.first)
assert(!w.instance_variable_get(:@passengers).key?(far.id),'Group loading reached another sector')
assert(field.send(:fortification_summary).include?('Posts:'),'Group occupancy missing')
assert(field.send(:garrison_line,seat.roster.find { |r| r[0]==circle.id }).include?('1 of 1'),'Circle post uses transport volume')

20.times { press.call(65); break if field.instance_variable_get(:@chosen_order)&.first==:upgrade }
choice=field.instance_variable_get(:@chosen_order)
assert_equal(:upgrade,choice.first)
assert_equal([near.id],choice.last,'Group upgrade included an out-of-sector tower or circle')
assert(said.last.include?('Gold'),'Group upgrade did not show its cost')
press.call(13)
assert(w.instance_variable_get(:@upgrades).key?(near.id),'Local tower did not start its upgrade')
assert(!w.instance_variable_get(:@upgrades).key?(far.id),'Remote tower upgraded')

# Explicit transport targeting uses the same Recall entry, with the full price.
w.send(:share_tech,0,:recall)
caster=w.send(:lent_unit,0,:mage,0)
plane=w.send(:lent_unit,0,:air_transport,1)
passenger=w.send(:lent_unit,0,:infantry,1)
w.send(:board_rider,plane,passenger)
view.directory_select([caster.id]); view.goto(1)
view.object=[1,[:own,plane.id]]
choice=view.actions.find { |c| c.first==:cast && c[1].first==:recall }
assert_equal([:recall,1,:air_transport,plane.id],choice[1])
assert(field.send(:order_label,choice).include?('Mana 200'),'Loaded Recall price is wrong')
assert_equal(:ok,view.execute(choice))

# An immune runic circle must not offer a conversion that the referee refuses.
w.send(:share_tech,0,:conversion)
priest=w.send(:lent_unit,0,:priest,0)
enemy_circle=w.send(:create,1,:rune_circle,1)
enemy_farm=w.send(:create,1,:farm,1)
view.directory_select([priest.id]); view.goto(1)
view.object=[1,[:entity,enemy_circle.id,1,:rune_circle]]
conversions=view.actions.select { |op,args,_| op==:cast && args.first==:conversion }
assert(conversions.none? { |_,args,_| args[2]==:rune_circle },'Immune circle was offered for conversion')
assert(conversions.any? { |_,args,_| args[2]==:farm },'Eligible building conversion disappeared')
puts 'Native map: local grouped posts and tower upgrades, circle occupancy, Recall target and price passed.'
