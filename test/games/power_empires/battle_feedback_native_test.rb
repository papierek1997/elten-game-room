# encoding: UTF-8
# frozen_string_literal: true
require_relative '../../support/duck_challenge_native'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),
  starts:[0,3],deposits:{},workers:1,gold:50,wood:235)
seat=r::Seat.new(w,0)
said=[]
field=r::Playfield.new(seat,announce:->(s){said<<s},choose:->(*){nil},objective:->{''},confirm:->(*){true})
view=field.instance_variable_get(:@view)
GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>'pl'})
ages=[0,3,1,1,0,3,0]
dragons=ages.map do |age|
  u=w.send(:lent_unit,0,:dragon,0)
  u.dragon_stage=age
  u
end
view.directory_select(dragons.map(&:id))
message=field.send(:describe_selection)
assert(message.start_with?('Sterujesz 7 smokami: 2 legendarne, 2 dorosłe i 3 młode.'),message)
assert_equal(ages,view.selection.map { |r| view.dragon_stage(r.first) })
words=field.send(:health_readout,view.selection)
assert(words.include?('2 legendarne, 2 dorosłe i 3 młode'),words)
assert_equal('Smoczy atak na B1',field.send(:alert_text,[0,:attack,1,:dragon,1]))
assert_equal('Środek',field.send(:plot_location,r::Terrain::CENTER))
w.send(:create,0,:forge,0)
w.send(:create,0,:mill,0)
posts=6.times.map { w.send(:create,0,:watchpost,0) }
other=w.send(:create,0,:watchpost,1)
view.goto(0)
view.directory_select(posts.map(&:id))
choice=view.actions.find { |op,arg,_| op==:upgrade && arg==:cannon_tower }
assert(choice,'No cannon upgrade')
text=field.send(:order_label,choice)
%w[6 60 18 5 50 15 10].each { |n| assert(text.include?(n),text) }
field.send(:issue_order,choice)
assert(said.last.include?('5 z 6') && said.last.include?('10'),said.last)
assert_equal([0,220],seat.summary.values_at(:gold,:wood))
assert_equal(5,w.instance_variable_get(:@upgrades).size)
assert(field.send(:alert_text,[520,:built,0,:cannon_tower,5]).include?('5.'),'Completed count')
field.send(:clear_failed_selection)
field.instance_variable_set(:@fortifications_pending,true)
field.dispatch(:next_object)
assert(said.last.include?('wszystkie'),said.last)
assert(field.instance_variable_get(:@chosen_order).last.include?(other.id),'Missing remote post')
field.dispatch(:previous_object)
assert(!field.instance_variable_get(:@chosen_order).last.include?(other.id),'Local command reached another field')
events=r::Alerts.new
assert_equal(nil,events.ingest([[1,:dragon_grown,0,1,4]],tick:1))
assert_equal(1,events.instance_variable_get(:@logs)[:economy].size)
events.ingest([[2,:growth_waiting,0,nil,1]],tick:2)
assert_equal(1,events.instance_variable_get(:@logs)[:alerts].size)
worker=seat.roster.find { |row| row[1]==:worker }
unit=w.instance_variable_get(:@entities)[worker.first]
unit.cargo=[0,1]
seat.roster.select { |row| %i[hall keep castle].include?(row[1]) }.each { |row| w.send(:kill,w.instance_variable_get(:@entities)[row[0]]) }
3.times { w.send(:gather_resources,unit,0,0,[:gather,0,0]) }
assert_equal(1,w.instance_variable_get(:@events).first.count { |e| e[1]==:no_store })
assert_equal([0,1],unit.cargo)
hall=w.send(:create,0,:hall,0)
unit.plot=hall.plot
w.send(:clear_resource_routes)
w.send(:gather_resources,unit,0,0,[:gather,0,0])
assert_equal(nil,unit.cargo)
assert_equal(1,seat.summary[:gold])
puts 'Dragon groups, grouped upgrade, storage and fortification feedback passed.'

# A command to all posts dispatches each garrison at home, even with the
# cursor on another sector. No keep or castle belongs to this group.
field.dispatch(:next_object)
soldier=w.send(:lent_unit,0,:infantry,1)
soldier.plot=other.plot
field.dispatch(:validate)
12.times {w.step}
assert_equal(other.id,soldier.aboard)
6.times do
  field.dispatch(:next_order)
  break if field.instance_variable_get(:@chosen_order)&.first==:unload
end
field.dispatch(:validate)
assert_equal(nil,soldier.aboard)
assert_equal(1,soldier.sector)
bank=w.instance_variable_get(:@economies).first
bank.deposit(100,100)
wall=w.send(:create,0,:earthwork,0,exit_to:1)
w.send(:create,0,:keep,0)
assert(field.send(:objects_here).any? { |id,txt| id==[:exit,1] && txt.include?('Wał ziemny') },'Own earthwork missing from exit')
field.dispatch(:next_object)
8.times do
  break if field.instance_variable_get(:@chosen_order)&.first==:upgrade && field.instance_variable_get(:@chosen_order)[1]==:wall
  field.dispatch(:next_order)
end
assert_equal(:wall,field.instance_variable_get(:@chosen_order)[1])
field.dispatch(:validate)
assert(w.instance_variable_get(:@upgrades).key?(wall.id),'Earthwork group upgrade was not started')
