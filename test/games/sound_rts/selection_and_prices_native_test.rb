# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/assertions'
require_relative '../../../lib/sound_rts/playfield'
require_relative '../../../lib/sound_rts/commander'
include GameRoomTest::Assertions

rts=GameRoomRTS
land=rts::Terrain.new(2,1,types:[:plain]*2,passages:[[0,1]])
world=rts::World.new(map:land,starts:[0,1],deposits:{},workers:3,gold:200,wood:200)
seat=rts::Seat.new(world,0)
said=[];menus=[]
field=rts::Playfield.new(seat,announce:->(line){said<<line},objective:->{''},
  choose:->(title,labels){menus<<[title,labels];nil},confirm:->(*){true})
grid=field.grid
view=field.instance_variable_get(:@view)
driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
form=GameRoomUI::Form.new([grid],program:Object.new,quiet:true)
form.instance_variable_set(:@wait,true)
driver.root=form
press=->(*keys){driver.keys=[keys,[]];2.times {driver.tick(form);form.update}}

SpeechOutput.reset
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
expected.each do |lang,(group,cost)|
  GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>lang})
  view.directory_select(workers.map(&:first))
  field.dispatch(:selection)
  assert(said.last.start_with?(group),"#{lang}: #{said.last}")
  view.directory_select([hall.first])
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
price=rts::Development::TECH.fetch(:longbows)
assert(menus.last.last.include?("Research: Longbows. Gold #{price[1]}, timber #{price[2]}"),'Research menu omitted its price')
assert_equal(:ok,seat.order(:research,[mill.first],:longbows))
items=field.send(:objects_here)
assert(items.any? { |target,text| target==[:own,mill.first] && text.include?('Research: Longbows') },'Browsing buildings omitted active research')
assert_equal([mill.first],view.selection.map(&:first),'Browsing changed controlled units')
assert_equal('Town hall 1',field.send(:own_label,hall.first))
view.directory_select([barracks.id])
(rts::Development::TECH.fetch(:longbows).last+5).times { world.step }
assert(seat.technologies[:known].include?(:longbows),'Research did not complete through the simulation')
field.dispatch(:production)
assert(menus.last.last.include?('Archer. Gold 5, timber 1, housing 1'),'Completed research did not unlock the priced recruit')
assert(menus.last.last.none? { |label| label.include?('Longbows') || label.include?('Requires:') },'Completed research leaked into the unlocked recruit label')
assert_equal(:ok,seat.order(:train_once,[barracks.id],:archer))
puts 'Native SoundRTS group/single selection, recall, Space, mixed groups and recruitment prices in five languages passed.'
