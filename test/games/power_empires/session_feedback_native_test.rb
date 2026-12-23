# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(6,1,types:[:meadow]*6,passages:(0...5).map { |s| [s,s+1] }),starts:[0,5],deposits:{},gold:1000,wood:1000)
seat=r::Seat.new(w,0);said=[];answers=[];menus=[]
field=r::Playfield.new(seat,objective:->{''},announce:->(s){said<<s},choose:->(title,labels){menus<<title;answers.shift},confirm:->(*){true})
view=field.instance_variable_get(:@view)
hall=seat.roster.find { |row| row[1]==:hall }
%i[barracks mill forge].each { |k| w.send(:create,0,k,0) }
keep=w.send(:create,0,:keep,0)
view.directory_select([keep.id])
plan=seat.tree.plans(:keep).find { |p| p[1]==:castle }
text=field.send(:plan_details,plan)
assert(text.include?('Requires: Stables.'),text)
assert(!text.include?('Barracks'),text)
reference=field.send(:plan_details,plan,unavailable:false)
assert(reference.include?('Barracks'),'Cost reference lost the full requirements')
worker=seat.roster.find { |row| row[1]==:worker }
view.directory_select([worker[0]])
wall=w.send(:create,0,:wall,0,exit_to:1)
text=field.send(:plan_details,seat.tree.plans(:worker).find { |p| p[1]==:earthwork })
assert(!text.include?('Requires:'),text)
assert(text.include?('There is no space to build here.'),text)
assert(field.send(:action_label,[:build,[:gate,0,1],[worker[0]]]).include?('East'),'Fortification direction missing')
assert_equal('Meadows',field.send(:terrain_label,:meadow))
assert_equal('Meadow',field.send(:label,:meadow))

view.goto(3);field.dispatch(:local_troops)
assert_equal('There are no troops of yours here.',said.last)
alerts=field.instance_variable_get(:@alerts)
alerts.ingest([[w.tick,:attack,0,:ranged,1]],tick:w.tick,audible:false)
field.send(:browse_event_history,-1)
assert_equal(3,view.sector,'Reading a buffer moved the map')

ship=w.send(:lent_unit,0,:air_transport,0)
mage=w.send(:lent_unit,0,:mage,0)
priest=w.send(:lent_unit,0,:priest,0)
necro=w.send(:lent_unit,0,:necromancer,0)
w.send(:board_rider,ship,mage)
view.directory_select([ship.id,priest.id,necro.id])
field.dispatch(:health)
current,maximum=[mage,priest,necro].map { |u| w.unit_mana(0,u.id) }.transpose.map(&:sum)
assert(said.last.include?("Mana #{current} of #{maximum}"),said.last)
assert(said.last.end_with?('Passengers: 1'),said.last)
assert_equal(nil,w.unit_mana(1,mage.id),'Mana leaked across ownership')
wire=r::Match.new(w,%w[A B]);remote=r::RemoteSeat.new(Object.new)
remote.send(:apply,:hello,nil,JSON.parse(JSON.generate(wire.query('A','hello'))))
remote.instance_variable_set(:@now,0.0)
after=0;ceiling=0
loop do
  page=JSON.parse(JSON.generate(wire.query('A','units',[after,ceiling])))
  remote.send(:apply,:units,[after,ceiling],page)
  break if page['done']
  after=page['rows'].last.first;ceiling=page['ceiling']
end
assert_equal(w.unit_mana(0,mage.id),remote.unit_mana(mage.id))
assert_equal('Going to cast: Meteor shower, E1.',field.send(:unit_activity,[priest.id,:mage,0,1,false,nil],[:cast,:storm,4]))
assert(field.send(:action_label,[:cast,[:storm,4],[priest.id]]).include?("Mana #{r::Development::MAGIC[:storm][2]}"),'Spell cost missing')

# Spells are grouped in history and do not speak over the player's navigation.
a=r::Alerts.new
assert_equal(nil,a.ingest([[10,:spell,2,:storm,1],[11,:spell,2,:storm,1]],tick:11))
a.select_channel(:combat)
note=a.browse(-1);assert_equal(2,note[4]);assert_equal(:spell,note[1])
assert(field.send(:alert_text,note).include?('Meteor shower'),'Spell name missing')
a=r::Alerts.new;a.user_input(0)
a.ingest([[0,:built,0,:mill,1]],tick:0)
assert_equal(nil,a.ingest([],tick:13),'Stale economy still spoke')
a.select_channel(:economy);assert_equal(:built,a.browse(-1)[1])

# Empty crew submenus return to the position list, not the battlefield.
w.send(:equip_unit,ship,:air_positions)
12.times { w.step }
view.directory_select([ship.id]);answers.concat([0,nil])
field.send(:choose_deck_crew,[:deck_crew,nil,[ship.id]])
assert_equal(['Firing-position crew','Firing-position crew'],menus.last(2))

# W keeps ordered research visible during another job and after pause/resume.
yard=w.send(:create,0,:shipyard,0)
assert_equal(:ok,seat.order(:research,[yard.id],:hull))
assert_equal(:ok,seat.order(:research,[yard.id],:fireproof))
assert_equal(:ok,seat.order(:research,[yard.id],:deck_positions))
156.times { w.step }
view.directory_select([yard.id]);field.dispatch(:health)
assert(said.last.include?('Research: Reinforced hulls, 20%.'),said.last)
row=seat.roster.find { |u| u[0]==yard.id }
assert_equal([:hull,:fireproof,:deck_positions],row[5][2])
text=field.send(:unit_activity,row,row[5])
expected=%i[hull fireproof deck_positions].map { |k| field.send(:label,k) }
assert_equal(expected,expected.sort_by { |name| text.index(name) },text)
assert_equal(:ok,seat.order(:pause_research,[yard.id]))
assert_equal(:ok,seat.order(:train_once,[yard.id],:boat))
24.times { w.step }
field.dispatch(:health)
assert(said.last.include?('Research: Reinforced hulls, 20%.'),'V lost paused research during recruitment')
row=seat.roster.find { |u| u[0]==yard.id }
assert(field.send(:unit_activity,row,row[5]).include?(expected.first),'Paused research disappeared')
assert_equal(:ok,seat.order(:resume_research,[yard.id]))
100.times { w.step }
field.dispatch(:health)
assert(said.last.include?('Research: Reinforced hulls, 40%.'),said.last)
remote.send(:apply,:technology,nil,JSON.parse(JSON.generate(wire.query('A','technology'))))
field.instance_variable_set(:@seat,remote)
remote_text=field.send(:health_readout,[seat.roster.find { |u| u[0]==yard.id }])
assert(remote_text.include?('Research: Reinforced hulls, 40%.'),'Remote participant lost research progress')
field.instance_variable_set(:@seat,seat)
{'en'=>'Research:','pl'=>'Badania:','cs'=>'Výzkum:','es'=>'Investigación:','ru'=>'Исследование:'}.each do |language,prefix|
  GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>language})
  field.dispatch(:health)
  assert(said.last.include?(prefix) && said.last.include?('40%'),"#{language}: #{said.last}")
end
puts 'Session native feedback: requirements, directions, buffer, mana, passenger totals, spells and empty-menu return passed.'
