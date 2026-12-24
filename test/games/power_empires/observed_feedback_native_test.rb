# frozen_string_literal: true
require_relative '../../support/background_help_native'
require EltenTestHost.file('src/ui/controls/grid_box.rb')
Object.send(:remove_const,:GridBox) if defined?(GridBox) && GridBox!=EltenAPI::Controls::GridBox
GridBox=EltenAPI::Controls::GridBox unless defined?(GridBox)
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),starts:[0,3],
  deposits:{},workers:1,gold:1000,wood:1000)
seat=r::Seat.new(w,0)
2.times { w.send(:create,0,:farm,0) }
said=[]
field=r::Playfield.new(seat,announce:->(s){said<<s;speak(s)},choose:->(*){},objective:->{'Defend the settlement.'},confirm:->(*){true})
view=field.instance_variable_get(:@view)
grid=field.grid
SpeechOutput.reset
grid.focus
assert_equal(1,said.size)
assert_equal(1,SpeechOutput.calls.size,'Native focus interrupted the opening')
assert(said.last.include?('Defend the settlement.'),'Opening omitted the objective')
field.introduce
assert_equal(1,said.size,'A later frame repeated the opening')
grid.focus
assert_equal(2,SpeechOutput.calls.size,'Returning focus lost the native grid readout')

# The table initially attaches its field with silent focus. The first active
# native map update must introduce the settlement before the first user key.
quiet_said=[]
quiet=r::Playfield.new(seat,announce:->(s){quiet_said<<s;speak(s)},choose:->(*){},objective:->{'Defend the settlement.'},confirm:->(*){true})
quiet.grid.focus(nil,nil,false)
assert(quiet_said.empty?,'Silent background attachment spoke before entering the map')
driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
form=GameRoomUI::Form.new([quiet.grid],quiet:true)
driver.tick(form);form.update
assert_equal(1,quiet_said.size,'First active update failed to introduce the silently attached map')
driver.tick(form);form.update
assert_equal(1,quiet_said.size,'Opening repeated on the next frame')

hall=seat.roster.find { |row| row[1]==:hall }
barracks=w.send(:create,0,:barracks,0)
w.send(:create,0,:mill,0)
view.directory_select([hall[0]])
upgrade=view.actions.find { |row| row.first==:upgrade }
assert(upgrade,'Fixture must offer an available upgrade')
cost=r::TechTree.upgrade_cost(:hall,:keep)
assert(field.send(:order_label,upgrade).include?("Gold #{cost[0]}"),'Available building upgrade has no price')
assert_equal(:ok,view.execute(upgrade))
view.directory_select([hall[0]])
locked=[:train,:worker,[4,0,1],[]]
assert(field.send(:plan_details,locked).include?('Recruitment is unavailable during the building upgrade.'),'Locked recruitment hid the running building upgrade')
180.times { w.step }
field.dispatch(:selection)
assert(said.last.include?('Upgrade in progress'),'Upgrade status was missing')
# Guests know the building's job before the detailed factory reply arrives.
seat.define_singleton_method(:factory) { |_id| nil }
field.dispatch(:unit_status)
assert_equal(1,said.last.scan('Upgrade in progress').size,'First status query missed the ongoing upgrade')
seat.singleton_class.remove_method(:factory)
field.dispatch(:unit_status)
assert_equal(1,said.last.scan('Upgrade in progress').size,'Factory details duplicated the upgrade')
field.dispatch(:health)
assert(said.last.include?('Upgrade: 20%.'),'V omitted upgrade progress')
assert(!said.last.include?('.0'),'Health contained meaningless decimal zeroes')
assert_equal(:ok,seat.order(:pause_upgrade,[hall[0]]))
field.dispatch(:buildings)
view.directory_select([hall[0]])
assert(field.send(:describe_selection).include?('Upgrade paused'),'Paused upgrade was missing')
assert_equal(:ok,seat.order(:train_once,[hall[0]],:worker))
field.dispatch(:health)
assert(said.last.include?('Upgrade: 20%.'),'Recruitment hid the paused upgrade progress')

view.directory_select([barracks.id])
5.times { assert_equal(:ok,seat.order(:train_once,[barracks.id],:archer)) }
text=field.send(:describe_selection)
assert(text.include?('Recruitment: 5 archers'),'Recruitment omitted the active or waiting archers')
assert(!text.include?('Currently:'),'Homogeneous recruitment repeated the active type')
2.times { assert_equal(:ok,seat.order(:train_once,[barracks.id],:infantry)) }
text=field.send(:describe_selection)
assert(text.include?('Recruitment: 5 archers, 2 infantry soldiers. Currently: Archer'),'Mixed recruitment omitted counts or current type')
seat.define_singleton_method(:factory) { |_id| nil }
field.dispatch(:unit_status)
assert(said.last.include?('Recruitment: 5 archers, 2 infantry soldiers. Currently: Archer'),'An uncached building lost its queue')
seat.singleton_class.remove_method(:factory)
wire=r::Match.new(w,%w[A B])
remote=r::RemoteSeat.new(Object.new)
remote.send(:apply,:factory,barracks.id,JSON.parse(JSON.generate(wire.query('A','factory',barracks.id))))
assert_equal(w.factory(0,barracks.id)[:recruitment],remote.instance_variable_get(:@factories)[barracks.id][:recruitment])

wall=w.send(:create,0,:wall,0,exit_to:1)
soldier=w.send(:lent_unit,0,:archer,0)
w.send(:board_rider,wall,soldier)
view.directory_select([wall.id]); view.goto(2)
release=view.actions.find { |row| row.first==:unload }
assert_equal([:unload,0,[wall.id]],release,'Remote cursor hid or redirected guard dismissal')
assert_equal(:ok,view.execute(release))
assert_equal(nil,soldier.aboard)
assert_equal(0,soldier.sector)

w.instance_variable_get(:@known)[0][:air_hull]=true
ship=w.send(:lent_unit,0,:air_transport,0)
view.directory_select([ship.id]);field.dispatch(:health)
assert_equal('Health: 45 of 45. Passengers: 0',said.last,'V ignored the reinforced hull')
puts 'Observed native feedback: one opening, upgrade price/status/V, concise mixed recruitment, remote counts and distant guard dismissal passed.'

# Tab describes a damaged building in ten-percent bands on the host and over
# the real sector query/decoder. Full buildings do not get an extra sentence.
enemy=w.send(:create,1,:guard,0)
enemy.hp=w.maximum_health(enemy)*0.57
view.goto(0)
line=field.send(:objects_here).find { |id,_| id==[:entity,enemy.id,1,:guard] }&.last
assert(line&.include?('Health 50%.'),line.inspect)
radio=r::RemoteSeat.new(Object.new)
wire=r::Match.new(w,%w[A B])
radio.send(:apply,:hello,nil,JSON.parse(JSON.generate(wire.query('A','hello',nil))))
radio.survey(0)
20.times do
  page=radio.instance_variable_get(:@sector_page)
  radio.send(:apply,:sector,[0,page],JSON.parse(JSON.generate(wire.query('A','sector',[0,page]))))
  break if radio.instance_variable_get(:@seen)
end
assert_equal(50,radio.objects(0).find { |row| row[0]==0 && row[1]==enemy.id }&.[](8),'Guest lost the health band')
enemy.hp=1
line=field.send(:objects_here).find { |id,_| id==[:entity,enemy.id,1,:guard] }&.last
assert(line&.include?('Health below 10%.'),line.inspect)
enemy.hp=w.maximum_health(enemy)
line=field.send(:objects_here).find { |id,_| id==[:entity,enemy.id,1,:guard] }&.last
assert(line && !line.include?('Health'),line.inspect)
