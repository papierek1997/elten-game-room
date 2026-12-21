# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
include GameRoomTest::Assertions

r=GameRoomPowerEmpires
world=r::World.new(map:r::Terrain.new(2,1,types:[:plain]*2,passages:[[0,1]]),
  starts:[0,1],deposits:{},workers:1,gold:500,wood:500)
seat=r::Seat.new(world,0)
said=[]
field=r::Playfield.new(seat,announce:->(s){said<<s},objective:->{''},choose:->(*){},confirm:->(*){true})
grid=field.grid
driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
chat=EditBox.new('Chat')
form=GameRoomUI::Form.new([grid,chat],program:Object.new,quiet:true)
form.extend(r::MapTabRouting)
form.instance_variable_set(:@wait,true)
driver.root=form
press=->(*keys){driver.keys=[keys,[]];2.times{driver.tick(form);form.update}}
view=field.instance_variable_get(:@view)
worker=seat.roster.find{|u|u[1]==:worker}.first
view.directory_select([worker])

mill=world.send(:create,0,:mill,0)
forge=world.send(:create,0,:forge,0)
assert_equal(:ok,seat.order(:research,[mill.id],:shafts))
13.times{world.step;field.receive_notices(world.take_events(0),tick:world.tick,audible:false)}
assert_equal(:ok,seat.order(:research,[forge.id],:steel))
500.times do
  world.step
  field.receive_notices(world.take_events(0),tick:world.tick,audible:false)
  break if ([:shafts,:steel]-seat.technologies[:known]).empty?
end
assert_equal([],[:shafts,:steel]-seat.technologies[:known])
assert(said.empty?,'Background history ingestion spoke over another screen')
press.call
assert(said.one? && said.first.include?('Settlement at A1'), 'The first active map frame must introduce the settlement once')
said.clear
assert_equal(nil,form.game_room_hotkey_action(5),'Map captured Elten volume down')
assert_equal(nil,form.game_room_hotkey_action(6),'Map captured Elten volume up')
press.call(17,16,187)
assert_equal(['Economy'],said)
assert_equal([worker],view.selection.map(&:first),'Switching channels changed control of the army')
assert_equal(0,field.cursor_sector)
press.call(17,189)
assert_equal(field.send(:alert_text,[world.tick,:researched,0,:steel,1]),said.last)
press.call(17,189)
assert_equal(field.send(:alert_text,[world.tick,:researched,0,:shafts,1]),said.last)
press.call(17,16,187)
assert_equal('Combat',said.last)
press.call(17,189)
assert_equal('No events in this channel.',said.last)
press.call(17,16,187)
assert_equal('Alerts',said.last)
press.call(17,16,187)
assert_equal('All',said.last)
press.call(17,16,189)
assert_equal('Alerts',said.last)
press.call(18,77)
assert_equal(1,form.index)
before=said.dup
press.call(17,16,187)
assert_equal(before,said)
press.call(18,77)
assert_equal(0,form.index)

# Labels resolve at presentation time on the same field.
{'en'=>'Economy','pl'=>'Gospodarka','cs'=>'Hospodářství','es'=>'Economía','ru'=>'Экономика'}.each do |language,expected|
  GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>language})
  field.instance_variable_get(:@alerts).select_channel(:all)
  press.call(17,16,187)
  assert_equal(expected,said.last)
end
puts 'Native event channels: real research pair, one announcement per shortcut, focus/selection, chat isolation and five languages passed.'
