# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require EltenTestHost.file('src/ui/controls/menu.rb')
require EltenTestHost.file('src/eapi/mainmenu.rb')
include GameRoomTest::Assertions

invitations=[]
program=Object.new
program.define_singleton_method(:switch_to_invited_table) { invitations<<:opened }
world=GameRoomPowerEmpires::World.new(map:GameRoomPowerEmpires::Terrain.new(2,1,types:[:plain,:plain],passages:[[0,1]]),
  starts:[0,1],deposits:{0=>[50,50],1=>[50,50]})
catapults=[world.send(:create,0,:catapult,0),world.send(:create,0,:catapult,1)].map(&:id)
seat=GameRoomPowerEmpires::Seat.new(world,0)
field=GameRoomPowerEmpires::Playfield.new(seat,announce:->(*){},choose:->(*){},objective:->{'Objective'},confirm:->(*){true},introduction:false)
chat=EditBox.new('Chat',text:'draft')
driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
form=GameRoomUI::Form.new([field.grid,chat],program:program,quiet:true)
form.extend(GameRoomPowerEmpires::MapTabRouting)
form.instance_variable_set(:@wait,true)
form.instance_variable_set(:@game_room_waiting,true)
driver.root=form
$activecontrols=[form,field.grid]
# This is the native global menu's accelerator list, processed before Form.
assert(GlobalMenu.ctitems.none? { |item| item[3]=='j' },'Global invitation accelerator steals Ctrl+J from the map')
driver.keys=[[17,74],[]]
2.times { driver.tick(form);form.update }
assert_equal(catapults,field.instance_variable_get(:@view).selection.map(&:first),'Ctrl+J did not select all catapults')
assert_equal([],invitations,'Selecting catapults opened invitations')
assert_equal(0,seat.summary[:sequence],'Selecting catapults issued a game order')

# The shortcut belongs to PG again outside the battlefield grid.
form.index=1
$activecontrols=[form,chat]
assert_equal(1,GlobalMenu.ctitems.count { |item| item[3]=='j' },'Chat lost its invitation shortcut')
driver.keys=[[17,74],[]]
2.times { driver.tick(form);form.update }
assert_equal([:opened],invitations,'Chat did not use the shared invitation path exactly once')
assert_equal('draft',chat.text,'Invitation shortcut changed the chat draft')
puts 'Native map Ctrl+J: global context accelerator and form handler respect catapult selection; chat invitations remain available.'
