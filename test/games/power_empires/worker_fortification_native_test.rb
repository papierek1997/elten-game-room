require_relative '../../support/duck_challenge_native'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

class WorkerMenuDriver < DuckChallengeNativeDriver
  attr_accessor :steps, :on_open
  def initialize(steps)
    super()
    @steps=steps
  end
  def tick(form)
    return snapshot([],[]) unless form.instance_variable_get(:@wait)
    if @release
      @release=false
      return snapshot([],[])
    end
    unless @opened
      @opened=true
      @on_open&.call(form)
    end
    key=@steps.shift
    raise 'Native menu did not consume its keys' unless key
    @release=true
    snapshot(tap(key),[])
  end
  def press(form,key)
    frame(form,[])
    frame(form,tap(key))
  end
end
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),starts:[0,3],
  deposits:{0=>[100,100]},workers:2,gold:100,wood:100)
seat=r::Seat.new(w,0)
said=[]
preferences=Object.new
def preferences.group_building_orders; true; end
field=r::Playfield.new(seat,announce:->(s){said<<s},choose:->(t,l){GameRoomUI.choose_index(t,l)},
  objective:->{''},confirm:->(*){true},presentation:preferences)
view=field.instance_variable_get(:@view)
workers=seat.roster.select { |row| row[1]==:worker }.map(&:first)
soldier=w.send(:lent_unit,0,:infantry,0)
enemy=w.send(:lent_unit,1,:infantry,0)
view.directory_select(workers)
combat=%i[advance patrol focus_fire block hold]
assert((view.actions.map(&:first)&combat).empty?,'Defensive workers exposed combat orders')

# The physical A key starts with Building, then resource orders; settings are
# one submenu and Escape from that child restores the spoken selection.
driver=WorkerMenuDriver.new([])
form=GameRoomUI::Form.new([field.grid],quiet:true)
driver.press(form,65)
assert_equal(:building_menu,field.instance_variable_get(:@chosen_order).first)
driver.press(form,65)
assert_equal(:work,field.instance_variable_get(:@chosen_order).first)
assert_equal(0,field.instance_variable_get(:@chosen_order)[1].first)
driver.press(form,65)
assert_equal(1,field.instance_variable_get(:@chosen_order)[1].first)
40.times do
  driver.press(form,65)
  break if field.instance_variable_get(:@chosen_order)&.first==:behavior_menu
end
assert_equal(:behavior_menu,field.instance_variable_get(:@chosen_order)&.first)
driver=WorkerMenuDriver.new([27])
driver.on_open=->(modal) do
  assert_equal(['Disable automatic gathering','Disable automatic repair','Offensive stance','Enable repeated searches'],modal.fields.first.options)
end
before=seat.summary[:sequence]
driver.frame(form,driver.tap(13))
assert_equal(before,seat.summary[:sequence])
assert(said.last.include?('workers'),said.last)
assert_equal(workers,view.selection.map(&:first))
assert(!EltenAPI::KeyboardState.current.pressed[27],'Escape leaked into the map')

# Changing stance through the real child menu reaches the normal order path.
driver=WorkerMenuDriver.new([40,40,13])
field.send(:choose_worker_behavior)
assert(seat.automation_flags(workers.first)[2]==:offensive,'Behavior did not change the stance')
assert(view.actions.any? { |c| c.first==:hold },'Offensive workers lost hold position')
seat.order(:mode_defensive,workers,nil)
view.directory_select(workers+[soldier.id])
attack=view.actions.find { |c| c.first==:advance }
assert_equal([soldier.id],attack.last,'Defensive workers inherited a soldier combat order')

gate=w.send(:create,0,:gate,0,exit_to:1)
wall=w.send(:create,0,:wall,1,exit_to:2)
mage_tower=w.send(:create,0,:tower,0)
w.send(:create,1,:guard,3)
w.send(:board_rider,gate,soldier)
field.send(:clear_failed_selection)
driver=WorkerMenuDriver.new([])
20.times do
  driver.press(form,87)
  break if field.instance_variable_get(:@fortifications_pending)
end
assert(field.instance_variable_get(:@fortifications_pending),'W never reached Fortifications')
assert_equal('Fortifications, Posts: 1 of 6',said.last)
assert(view.selection.empty?,'Virtual group retained a controllable worker')
driver=WorkerMenuDriver.new([27])
driver.on_open=->(modal) do
  labels=modal.fields.first.options
  assert_equal(2,labels.size,'Mage tower or enemy fortification entered the defense group')
  assert(labels.any? { |s| s.include?('Posts: 1 of 2, A1, East') },'Individual occupancy disappeared')
end
driver.frame(form,driver.tap(13))
assert_equal('Fortifications, Posts: 1 of 6',said.last)
assert(field.instance_variable_get(:@fortifications_pending),'Escape lost the virtual group')
driver=WorkerMenuDriver.new([13])
driver.frame(form,driver.tap(13))
assert_equal([wall.id],view.selection.map(&:first),'Enter did not select the individual fortification')
assert(said.last.include?('B1, East'),said.last)
driver=WorkerMenuDriver.new([])
visited=[]
10.times do
  driver.press(form,87)
  visited<<view.selection.first&.first
end
assert(visited.include?(mage_tower.id),'Mage tower disappeared from normal W cycling')

# A disappearing entry is revalidated after the modal; no stale selection.
field.instance_variable_set(:@fortifications_pending,true)
view.clear
driver=WorkerMenuDriver.new([13])
driver.on_open=->(_){w.send(:kill,wall)}
driver.frame(form,driver.tap(13))
assert(view.selection.empty?,'Destroyed building became selected')
assert_equal('That unit is no longer available.',said.last)

# A remote roster being paginated must not show incomplete occupancy or
# select a partly received defense list when Enter follows W.
complete=false
seat.define_singleton_method(:roster_complete?) { complete }
driver=WorkerMenuDriver.new([])
driver.press(form,87)
assert_equal(:buildings,field.instance_variable_get(:@pending_selection))
assert(view.selection.empty?,'Partial roster selected a building')
field.instance_variable_set(:@fortifications_pending,true)
driver.press(form,13)
assert_equal(:validate,field.instance_variable_get(:@pending_selection))
complete=true
driver=WorkerMenuDriver.new([13])
field.dispatch(:validate)
assert_equal([gate.id],view.selection.map(&:first),'Complete roster did not resume the pending group choice')
puts 'Worker/fortification native menus: A order, behavior Escape/Enter, mixed-army eligibility, W group/occupancy, individual choice and stale entries passed.'
