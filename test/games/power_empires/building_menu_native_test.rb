# encoding: UTF-8
# frozen_string_literal: true
require_relative '../../support/duck_challenge_native'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

class BuildingPreferencesFixture
  def initialize; @data={}; end
  def read_json(path,default:); @data.fetch(path,default).dup; end
  def update_json(path,default:)
    data=read_json(path,default:default)
    yield data
    @data[path]=data
  end
end
class BuildingChoiceDriver < DuckChallengeNativeDriver
  attr_accessor :steps, :on_open, :on_frame
  attr_reader :modal, :selected
  def initialize(steps)
    super()
    @steps=steps; @frames=0
  end
  def tick(form)
    return snapshot([],[]) unless form.instance_variable_get(:@wait)
    @frames+=1
    raise 'Building menu did not consume the native key sequence' if @frames>12
    unless @modal
      @modal=form
      assert(form.fields.first.instance_of?(ListBox),'Expected the native searchable list')
      @on_open&.call(form.fields.first)
    end
    key,characters=@steps.shift
    raise 'Building menu needed an extra key' unless key
    @on_frame&.call(form,key)
    @selected=form.fields.first.index
    EltenWindow.duck_characters=characters.to_s
    snapshot(tap(key),[])
  end
end

GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>'pl'})
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),starts:[0,3],
  deposits:{},workers:2,gold:1000,wood:1000)
seat=r::Seat.new(w,0); said=[]
storage=BuildingPreferencesFixture.new
settings=r::PresentationSettings.new(storage)
field=r::Playfield.new(seat,announce:->(s){said<<s},objective:->{''},presentation:settings,
  choose:->(title,labels){GameRoomUI.choose_index(title,labels)},confirm:->(*){true})
view=field.instance_variable_get(:@view)
workers=seat.roster.select { |row| row[1]==:worker }.map(&:first)
view.directory_select(workers)
# Native Tab enters the full catalog; locked entries remain read-only.
bank=w.instance_variable_get(:@economies)[0]
saved_bank=bank.gold,bank.wood
bank.instance_variable_set(:@gold,0); bank.instance_variable_set(:@wood,0)
driver=BuildingChoiceDriver.new([[0x09,nil],[0x53,'s'],[0x0d,nil]])
driver.on_open=->(list) do
  assert(list.options.first.start_with?('Ratusz'),'Development order must start with the settlement')
  assert(list.options.any? { |s| s.start_with?('Farma') },'Unlocked plans disappeared without resources')
  assert(list.options.none? { |s| s.start_with?('Stajnie') },'Locked plans leaked into the first list')
end
driver.on_frame=->(form,key) do
  if key==0x53
    assert_equal(1,form.index,'Tab did not enter the full native catalog')
    assert(form.fields[1].options.any? { |s| s.start_with?('Stajnie') },'Full catalog omitted the stables')
  end
end
before=seat.summary[:sequence]
field.send(:choose_building)
assert_equal(before,seat.summary[:sequence],'Selecting a locked building issued a command')
bank.instance_variable_set(:@gold,saved_bank[0]); bank.instance_variable_set(:@wood,saved_bank[1])
driver=BuildingChoiceDriver.new([[0x52,'r'],[0x0d,nil]])
driver.on_open=->(list){assert(list.options.any? { |s| s.start_with?('Ratusz') && s.include?('Złoto') },'Building name and price missing')}
before=seat.summary[:sequence]
field.send(:issue_order,[:building_menu,nil,workers],0)
assert_equal(before+1,seat.summary[:sequence],'Enter did not submit exactly one group order')
assert(w.roster(0).any? { |row| row[1]==:hall && row[4] },'Native R did not select the town hall')
assert(!EltenAPI::KeyboardState.current.pressed[0x0d],'Menu leaked Enter to the map')

# Escape preserves both the selection and spoken orientation.
driver=BuildingChoiceDriver.new([[0x1b,nil]])
before=seat.summary[:sequence]
field.send(:choose_building)
assert_equal(before,seat.summary[:sequence])
assert_equal(workers,view.selection.map(&:first))
assert(said.last.start_with?('Sterujesz 2 jednostkami: robotnicy.'),said.last)
assert(!EltenAPI::KeyboardState.current.pressed[0x1b],'Menu leaked Escape')

# An unknown location has no available plans, but Tab still opens the useful
# full catalog; Escape returns to the same worker selection.
view.goto(2)
driver=BuildingChoiceDriver.new([[0x0d,nil],[0x09,nil],[0x1b,nil]])
driver.on_open=->(list){assert(list.options.empty?,'Unknown ground exposed available buildings')}
driver.on_frame=->(form,key){assert_equal(1,form.index) if key==0x1b}
field.send(:choose_building)
assert(driver.steps.empty?,'Enter on an empty list closed the catalog before Tab could switch lists')
assert_equal(workers,view.selection.map(&:first))
view.goto(0)

# The first W is the earthwork, not Workshop; a fortification retains its exit.
driver=BuildingChoiceDriver.new([[0x57,'w'],[0x0d,nil]])
field.send(:choose_building)
assert(w.roster(0).any? { |row| row[1]==:earthwork && row[4] },'Native W lost the earthwork/exit choice')

# A selected worker dying while a modal is open cannot submit a stale order.
view.directory_select([workers.first])
driver=BuildingChoiceDriver.new([[0x52,'r'],[0x0d,nil]])
driver.on_open=->(_list){view.clear}
before=seat.summary[:sequence]
field.send(:choose_building)
assert_equal(before,seat.summary[:sequence])

# Private setting survives a new presentation instance and restores the flat list.
driver=BuildingChoiceDriver.new([[0x28,nil],[0x0d,nil]])
field.send(:building_settings)
assert(!r::PresentationSettings.new(storage).group_building_orders,'Setting did not survive reopening')
view.directory_select(workers)
raw=field.send(:order_options)
assert_equal(raw,field.send(:grouped_building_orders,raw))
settings.save_grouping(true)
assert_equal(1,field.send(:grouped_building_orders,raw).count { |c| c.first==:building_menu })
assert(field.send(:grouped_building_orders,raw).none? { |c| c.first==:build },'Flat builds remained grouped')
# A/Shift+A reach the virtual order through the real map keyboard, then Enter
# opens one child list. Returning Escape cannot also clear the parent selection.
form=GameRoomUI::Form.new([field.grid],quiet:true)
form.instance_variable_set(:@wait,true)
parent=$native_tutorial_driver=BackgroundHelpNativeDriver.new
parent.root=form
press=->(*keys){parent.keys=[keys,[]];2.times {parent.tick(form);form.update}}
field.instance_variable_set(:@chosen_order,nil)
50.times do
  press.call(65)
  break if field.instance_variable_get(:@chosen_order)&.first==:building_menu
end
assert_equal(:building_menu,field.instance_variable_get(:@chosen_order)&.first)
press.call(16,65)
press.call(65)
assert_equal(:building_menu,field.instance_variable_get(:@chosen_order)&.first)
driver=BuildingChoiceDriver.new([[0x1b,nil]])
form.instance_variable_set(:@wait,false)
driver.frame(form,driver.tap(0x0d))
assert(driver.modal,'Enter did not open the child menu')
assert_equal(workers,view.selection.map(&:first))
puts 'Native building menu: R/W letter navigation, prices, one group action, Escape orientation, stale selection and private flat/grouped preference passed.'
