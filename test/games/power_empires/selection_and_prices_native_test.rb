# encoding: UTF-8
# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/scenarios'
include GameRoomTest::Assertions

pe=GameRoomPowerEmpires
land=pe::Terrain.new(2,1,types:[:plain]*2,passages:[[0,1]])
world=pe::World.new(map:land,starts:[0,1],deposits:{},workers:3,gold:200,wood:200)
seat=pe::Seat.new(world,0)
said=[];menus=[]
field=pe::Playfield.new(seat,announce:->(line){said<<line},objective:->{''},
  choose:->(title,labels){menus<<[title,labels];nil},confirm:->(*){true})
grid=field.grid
view=field.instance_variable_get(:@view)
driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
form=GameRoomUI::Form.new([grid],program:Object.new,quiet:true)
form.instance_variable_set(:@wait,true)
driver.root=form
press=->(*keys){driver.keys=[keys,[]];2.times {driver.tick(form);form.update}}

SpeechOutput.reset
press.call(88)
assert_equal('Timber: 200.',said.last)
field.dispatch(:economy)
assert(!said.last.include?('Stone'),said.last)
assert_equal('Not enough gold or timber.',field.send(:problem,:resources))
press.call(17,69)
assert_equal('You control 3 units: workers. A1. Idle',said.last)
assert_equal(3,view.selection.size)
assert(SpeechOutput.calls.empty?,'The native grid interrupted the group announcement')
press.call(17,54)
press.call(69);press.call(69)
assert_equal('Worker 3. A1. Idle',said.last)
press.call(54)
assert_equal('You control 3 units: workers. A1. Idle',said.last)
press.call(32)
assert_equal('You control 3 units: workers. A1',said.last)
assert_equal(3,view.selection.size,'Space reduced the group to its listening anchor')

foot=world.send(:lent_unit,0,:infantry,0)
workers=seat.roster.select { |row| row[1]==:worker }
view.directory_select([workers.first.first,foot.id])
field.dispatch(:selection)
assert_equal('You control 2 units: workers 1, infantry 1. A1',said.last)

# Language changes on the same field must update both group counts and prices.
expected={
  'en'=>['You control 3 units: workers.','Worker. Gold 4, housing 1'],
  'pl'=>['Sterujesz 3 jednostkami: robotnicy.','Robotnik. Złoto 4, miejsca 1'],
  'cs'=>['Ovládáte 3 jednotky: dělníci.','Zlato 4, místa 1'],
  'es'=>['Controlas 3 unidades: trabajadores.','Oro 4, plazas 1'],
  'ru'=>['Под вашим управлением 3 единицы: рабочие.','Золото 4, места 1']
}
hall=seat.roster.find { |row| row[1]==:hall }
# W, reverse W and the Tab list must use the same local plot as zoom.
town=world.instance_variable_get(:@entities).fetch(hall.first)
original_plot=town.plot
town.plot=pe::Terrain.point(-30,-25)
[-1,1].each do |step|
  view.clear
  step==1 ? press.call(87) : press.call(16,87)
  assert(said.last.include?('A1, Northwest'),said.last)
end
assert(field.send(:objects_here).to_h.fetch([:own,town.id]).include?('A1, Northwest'),'Missing own building position on Tab')
town.plot=pe::Terrain::CENTER
assert(field.send(:unit_line,hall).include?('A1, Centre'),'Missing centre')
town.plot=original_plot
expected.each do |lang,(group,cost)|
  GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>lang})
  view.directory_select(workers.map(&:first))
  field.dispatch(:selection)
  assert(said.last.start_with?(group),"#{lang}: #{said.last}")
  view.directory_select([hall.first])
  if lang=='pl'
    town.plot=pe::Terrain.point(24,-20)
    assert(field.send(:describe_selection).include?('A1, Północny wschód'),field.send(:describe_selection))
    town.plot=original_plot
  end
  field.dispatch(:production)
  labels=menus.last.last
  assert(labels.any? { |label| label.include?(cost) },"#{lang}: #{labels.inspect}")
  assert(labels.none? { |label| label.include?('Not available now.') },'Available recruitment was marked unavailable')
end
GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>'en'})
world.send(:create,0,:farm,0) # Space for the recruit after adding the mixed-group soldier.
view.directory_select([hall.first])
field.dispatch(:clear)
press.call(87)
before=seat.summary.values_at(:gold,:wood,:sequence)
press.call(65)
assert_equal(expected['en'][1],said.last)
assert_equal(before,seat.summary.values_at(:gold,:wood,:sequence),'Reading the price bought a recruit')
press.call(13)
assert_equal(before[0]-4,seat.summary[:gold],'The displayed price differs from the charged price')
field.dispatch(:repeat_order)
assert_equal(expected['en'][1],said.last)
field.dispatch(:production)
assert(menus.last.last.include?('Keep training: Worker. Gold 4, housing 1'),'Continuous recruitment omitted the price')
field.dispatch(:pick_mnemonic)
assert(said.last.include?(expected['en'][1]),'Mnemonic choices omitted the price')
field.dispatch(:escape_map)
field.dispatch(:selection)
assert(!said.last.include?('Gold 4'),'Activity inspection should not repeat recruitment prices')
assert_equal(:train,view.selection.first[5].first)

# Locked units retain the existing prerequisites. Once unlocked, the same
# price appears without the building name or any cost for that building.
barracks=world.send(:create,0,:barracks,0)
field.dispatch(:clear)
view.directory_select([barracks.id])
field.dispatch(:next_unavailable)
assert(said.last.include?('Requires: Mill.'),said.last)
assert(said.last.include?('Gold: 5. Timber: 1.'),said.last)
assert(said.last.index('Requires:')<said.last.index('Gold:'),'Locked recruit announced cost before requirements')
world.send(:create,0,:mill,0)
field.dispatch(:production)
assert(menus.last.last.include?('Archer. Gold 5, timber 1, housing 1'),'Unlocked archer did not use its recruitment price')
assert(menus.last.last.none? { |label| label.include?('Requires:') || label.include?('Mill') },'Unlocked recruitment repeated its building requirement')

# A future map may also require research for a recruit. Add that requirement
# only to this fixture's tree; keep the actual validator, researcher and UI.
research_tree=world.tree.dup
base_list=research_tree.method(:list)
research_tree.define_singleton_method(:list) do |kind,property|
  values=base_list.call(kind,property)
  kind==:archer && property=='requirements' ? values+[:longbows] : values
end
world.instance_variable_set(:@tree,research_tree)
field.dispatch(:clear)
view.directory_select([barracks.id])
field.dispatch(:next_unavailable)
assert(said.last.include?('Requires: Longbows.'),said.last)
assert(!said.last.include?('Mill'),'Already completed building was reported as missing')
assert(said.last.index('Longbows')<said.last.index('Gold:'),'Required research followed the cost')
funds=seat.summary.values_at(:gold,:wood)
assert_equal(:prerequisite,seat.order(:train_once,[barracks.id],:archer))
assert_equal(funds,seat.summary.values_at(:gold,:wood),'Refused training charged resources')
mill=seat.roster.find { |row| row[1]==:mill }
view.directory_select([mill.first])
field.dispatch(:production)
price=pe::Development::TECH.fetch(:longbows)
assert(menus.last.last.include?("Research: Longbows. Gold #{price[1]}, timber #{price[2]}"),'Research menu omitted its price')
assert_equal(:ok,seat.order(:research,[mill.first],:longbows))
field.dispatch(:selection)
assert_equal(1, said.last.scan('Research: Longbows').size, 'Selected mill must report active research once')
assert(!said.last.include?('Gold'), 'Reading active research repeated the price')
items=field.send(:objects_here)
assert(items.any? { |target,text| target==[:own,mill.first] && text.include?('Research: Longbows') },'Browsing buildings omitted active research')
assert_equal([mill.first],view.selection.map(&:first),'Browsing changed controlled units')
assert_equal('Town hall 1',field.send(:own_label,hall.first))
view.directory_select([barracks.id])
(pe::Development::TECH.fetch(:longbows).last+5).times { world.step }
assert(seat.technologies[:known].include?(:longbows),'Research did not complete through the simulation')
field.dispatch(:production)
assert(menus.last.last.include?('Archer. Gold 5, timber 1, housing 1'),'Completed research did not unlock the priced recruit')
assert(menus.last.last.none? { |label| label.include?('Longbows') || label.include?('Requires:') },'Completed research leaked into the unlocked recruit label')
assert_equal(:ok,seat.order(:train_once,[barracks.id],:archer))
# Use the actual quarry map, including the zero starting stock. The very
# same X key must read current totals, independent of the selected sector.
GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>'pl'})
quarry=pe::World.new(**pe::Scenarios.skirmish('jl4',2,seed:19))
quarry_seat=pe::Seat.new(quarry,0)
qfield=pe::Playfield.new(quarry_seat,announce:->(line){said<<line},objective:->{''},
  choose:->(*){nil},confirm:->(*){false})
form=GameRoomUI::Form.new([qfield.grid],program:Object.new,quiet:true)
form.extend(pe::MapTabRouting)
form.instance_variable_set(:@wait,true)
driver.root=form
press.call(88)
assert_equal('Drewno 10. Kamień 0.',said.last)
quarry.instance_variable_get(:@economies).fetch(0).deposit(0,5,10)
press.call(88)
assert_equal('Drewno 15. Kamień 10.',said.last)
qfield.dispatch(:economy)
assert_equal('Złoto: 10. Drewno 15. Kamień 10. Zajęte miejsca: 1 z 9.',said.last)
press.call(90)
assert_equal('Złoto: 10.',said.last)
press.call(67)
assert_equal('Zajęte miejsca: 1 z 9.',said.last)
assert_equal(0,quarry_seat.summary[:sequence])
qview=qfield.instance_variable_get(:@view)
tower=quarry_seat.roster.find { |r| r[1]==:tower }
qview.directory_select([tower.first])
golem=qview.actions.find { |a| a.first(2)==[:train_once,:stone_golem] }
assert(golem,'Missing the golem order on the quarry map')
qfield.send(:issue_order,golem)
assert_equal([10,15,0],quarry_seat.summary.values_at(:gold,:wood,:stone))
qfield.send(:issue_order,golem)
assert_equal('Brakuje: Kamień 10.',said.last)
assert_equal([10,15,0],quarry_seat.summary.values_at(:gold,:wood,:stone))
press.call(88)
assert_equal('Drewno 15. Kamień 0.',said.last)
# Tab reads the position of the object being browsed, not the current
# selection. Reversing the list must use the latest position, even on a
# different side of the sector. Test the map keys via the native grid.
sector=qview.sector
soldier=quarry.send(:lent_unit,0,:infantry,sector)
siege=quarry.send(:lent_unit,1,:catapult,sector)
soldier.plot=pe::Terrain.point(-30,-25)
siege.plot=pe::Terrain.point(32,26)
read_object=->(target,reverse) do
  list=qfield.send(:objects_here)
  assert(list.to_h.key?(target),target.inspect)
  list.size.times do
    reverse ? press.call(16,9) : press.call(9)
    break if qfield.instance_variable_get(:@target)==[sector,target]
  end
  assert_equal([sector,target],qfield.instance_variable_get(:@target))
  said.last
end
chosen=qview.selection.map(&:first)
line=read_object.call([:own,soldier.id],false)
assert(line.include?('Północny zachód'),line)
line=read_object.call([:entity,siege.id,1,:catapult],false)
assert(line.include?('Południowy wschód'),line)
soldier.plot=pe::Terrain::CENTER
line=read_object.call([:own,soldier.id],true)
assert(line.include?('Środek'),line)
assert_equal(chosen,qview.selection.map(&:first))
assert(!qfield.send(:unit_line,quarry_seat.roster.find { |r| r[0]==soldier.id }).include?('Środek'), 'Tab extended ordinary unit selection')
quarry.send(:kill,siege)
# The last load leaves a meadow before it reaches the depot.
worker=quarry_seat.roster.find { |r| r[1]==:worker }
sector=worker[2]
node=quarry.instance_variable_get(:@resource_nodes).fetch(sector).find { |r| r[0]==2 }
point=node[2]
node[1]=quarry.instance_variable_get(:@stock).fetch(sector)[2]=1
assert_equal(:ok,quarry_seat.order(:work,[worker.first],[sector,2,point]))
200.times do
  break if quarry_seat.objects(sector).include?([2,point])
  quarry.step
end
assert(quarry_seat.objects(sector).include?([2,point]),'Exhausted quarry did not become a meadow')
assert(!quarry_seat.objects(sector).any? { |r| r.first(3)==[1,point,2] },'Empty quarry still listed')
assert_equal(0,quarry_seat.summary[:stone])
200.times do
  break if quarry_seat.summary[:stone].positive?
  quarry.step
end
assert(quarry_seat.summary[:stone].positive?,'The last stone was never delivered')
press.call(88)
assert_equal("Drewno 15. Kamień #{quarry_seat.summary[:stone]}.",said.last)
puts 'Native Power Empires group/single selection, recall, Space, mixed groups and recruitment prices in five languages passed.'
