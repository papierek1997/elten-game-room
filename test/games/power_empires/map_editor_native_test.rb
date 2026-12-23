# encoding: UTF-8
# frozen_string_literal: true
require_relative '../../support/duck_challenge_native'
require EltenTestHost.file('src/ui/controls/check_box.rb')
CheckBox=EltenAPI::Controls::CheckBox unless defined?(CheckBox) && CheckBox.equal?(EltenAPI::Controls::CheckBox)
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/map_editor'
require_relative '../../../games/catalog'
include GameRoomTest::Assertions

class MapDesignDriver
  def initialize(inputs)
    @steps,@previous,@frames=inputs,[],0
    $native_tutorial_driver=self
    EltenAPI::KeyboardState.reset
  end
  def tick(form)
    @frames+=1
    raise 'Editor did not close' if @frames>320
    keys=[]
    if form.is_a?(GameRoomUI::Form) && form.instance_variable_get(:@wait)
      step=@steps.shift
      raise "Missing editor input, #{form.fields.first.class}, #{form.fields.first.header}, #{form.index}" unless step
      step.respond_to?(:call) ? step.call(form) : keys=step
    end
    raw="\0"*256
    keys.each { |k| raw.setbyte(k,0x80) }
    events=(@previous-keys).map { |k| [k,false] }+(keys-@previous).map { |k| [k,true] }
    EltenAPI::KeyboardState.update(raw_state:raw,events:events,now:@frames*0.1,pressed_implies_held:false,synthesize_repeats:false)
    @previous=keys
    $input_frame_serial=$input_frame_serial.to_i+1
    $keyboard_state_frame_serial=$input_frame_serial
    $keyboard_state_frame_thread=Thread.current
    $activecontrols=[]
  end
end

class MapDesignProgram
  def initialize; @db={}; end
  def read_json(name,default:); @db.fetch(name,default); end
  def update_json(name,default:)
    doc=read_json(name,default:default)
    yield doc
    @db[name]=JSON.parse(JSON.generate(doc))
  end
end

# Native list alerts also query the Braille device list on the pinned host.
def SpeechOutput.list; []; end unless SpeechOutput.respond_to?(:list)
def Session.name; 'Alice'; end
def Session.token; 'first-editor-visit'; end
pe=GameRoomPowerEmpires
game=GameRoomGames::CATALOG.build('power_empires')
assert_equal('design',game.normalize_options({'mode'=>'design'})['mode'])
program=MapDesignProgram.new
editor=pe::MapEditor.new(program,account:'Alice')
# Use the host task runner even though the persistent files are in memory.
old_runtime=Thread.current[:game_room_test_runtime]
Thread.current[:game_room_test_runtime] ||= TestTaskRuntime.new
project=pe::MapProject.build(name:'Test',width:3,height:2)
project.set_terrain(4,'cave')
project.cells[3]['nodes']=[[0,80]]
kinds=pe::ProjectExplorer.profiles(project)
quit_editor=[[27],[],->(f){
  assert_equal('Leave the map editor?',f.fields.first.header)
  assert_equal(['No','Yes'],f.fields.first.options)
  assert_equal(0,f.fields.first.index)
},[40],[],[13]]
inputs=[
  ->(f){assert_equal('A1',f.fields.first.coordinate_label)},
  [9],[],[192],[],
  ->(f){
    assert_equal(['Ground units','Water units','Flying units'],f.fields.first.options)
    assert_equal([],f.fields.first.multiselections)
    assert_equal([],f.fields[1].multiselections)
    assert(f.fields[1].options.last.end_with?('Wings folded'),'Missing folded dragon in the explorer')
  },
  [13],[],[40],[],[40],[],[32],[],[9],[],
  ->(f){
    assert_equal(1,f.index)
    assert_equal([2],f.fields.first.multiselections)
    assert_equal(kinds.each_index.select { |i| pe::ProjectExplorer.medium(kinds[i])==:air },f.fields[1].multiselections)
  },
  [13],[],[39],->(_f){assert_equal('A1',editor.grid.coordinate_label)},
  [192],[],[39],->(_f){assert_equal('B1',editor.grid.coordinate_label)},
  [37],[],[192],[],[32],[],[13],[],[39],->(_f){assert_equal('B1',editor.grid.coordinate_label)},
  [192],[],[13],[],[13],[],
  ->(f){assert_equal('Terrain',f.fields.first.header);f.fields.first.index=pe::Terrain::TYPES.index(:forest)},
  [13],->(_f){assert_equal('forest',project.cells[4]['type'])},
  [17,90],->(_f){assert_equal('cave',project.cells[4]['type'])},
  [17,89],->(_f){assert_equal('forest',project.cells[4]['type'])},
  [17,83],[],*quit_editor
]
MapDesignDriver.new(inputs)
editor.send(:edit,project,new_file:false)
assert_equal([],inputs)
assert_equal(project.data,pe::ProjectLibrary.new(program,'alice').open('Test').data)
puts 'Map editor: keyboard, native forms, exploration, edit, undo, redo, save and return passed.'

# Advisory results are navigable and must not prevent a test or edit the map.
advisory=pe::MapProject.build(name:'Routes',width:5,height:1,players:2)
advisory.start_here(1,0,true)
advisory.start_here(2,4,true)
advisory.cells[2]['army'] << [0,'archer',2,100]
advisory.claim_on_entry(0,1)
saved=JSON.generate(advisory.data)
route_editor=pe::MapEditor.new(program,account:'Alice')
inputs=[[],[77],[],[40],[],[13],[],
  ->(f){
    list=f.fields.first
    assert(list.header.include?('Map warnings'),'Expected map warnings')
    assert(list.options.any? { |s| s.include?('Wood') },'Missing resource detail')
    list.index=list.options.index { |s| s.include?('Unequal distances') }
  },[13],[],->(_f){assert_equal('B1',route_editor.grid.coordinate_label)},*quit_editor]
MapDesignDriver.new(inputs)
route_editor.send(:edit,advisory,new_file:false)
assert_equal([],inputs)
assert(route_editor.send(:check_project,2,testing:true),'An advisory must not prevent testing')
assert_equal(saved,JSON.generate(advisory.data))

# Real Space, Tab, Shift+Tab and Enter on both lists and on the reset button.
probe=pe::MapEditor.new(program,account:'Alice')
reported=[]
probe.define_singleton_method(:speak) { |s| reported<<s }
probe.instance_variable_set(:@project,project)
by_medium=kinds.each_index.group_by { |i| pe::ProjectExplorer.medium(kinds[i]) }
assert(by_medium[:land].include?(kinds.index(:walking_dragon)),'The folded dragon belongs in the ground group')
inputs=[[],[32],[],[9],[],
  ->(f){assert_equal(by_medium[:land],f.fields[1].multiselections)},
  [32],[],[16,9],[],
  ->(f){assert_equal([],f.fields[0].multiselections)},
  [40],[],[32],[],[9],[],
  ->(f){
    assert_equal([1],f.fields[0].multiselections)
    assert_equal(((by_medium[:land]-[0])+by_medium[:water]).sort,f.fields[1].multiselections)
  },
  [32],[],->(f){assert_equal([0,1],f.fields[0].multiselections)},
  [9],[],[13],[],
  ->(f){
    assert_equal([],f.fields[0].multiselections)
    assert_equal([],f.fields[1].multiselections)
    assert_equal('Selection cleared.',reported.last)
  },
  [16,9],[],[13],[],
  ->(f){assert_equal('Select at least one unit.',reported.last); f.fields[1].index=kinds.index(:mage)},
  [32],[],[13]]
MapDesignDriver.new(inputs)
assert_equal([:mage],probe.send(:expedition).kinds)
assert_equal([],inputs)
puts 'Movement groups, exceptions, clear, empty selection and manual selection passed.'

meadows=pe::MapProject.build(name:'Meadows',width:2,height:1,plots:20,terrain:'meadow')
meadows.set_terrain(1,'cave')
meadows.cells[1]['plots']=0
reported.clear
inputs=[[],->(_f){assert(!probe.send(:description).include?('More objects'),'Do not repeat the meadows in the overview')}]
20.times { inputs.concat([[9],[]]) }
inputs.concat([->(_f){
    assert_equal(20,reported.size)
    points=pe::ProjectBoard.new(meadows).map.plots[0]
    points.each_with_index do |point,i|
      assert_equal("Meadow #{i+1}, #{probe.send(:sector_direction,point)}",reported[i])
    end
  },
  [9],[],->(_f){assert_equal(reported.first,reported.last)},
  [16,9],[],->(_f){assert_equal(reported[19],reported.last)},
  [13],[],->(f){
    assert_equal(['Terrain: Meadows','Land passages: East','Meadows: 20','Resource deposits: None',
      'Units and buildings: 0','Starting sector: None','High ground: No','No flights: No'],f.fields.first.options)
  },[27],[],[32],[],[39],[],[32],[],[13],[],
  ->(f){
    assert_equal(['Terrain: Different values','Meadows: Different values','Resource deposits: None',
      'High ground: No','No flights: Different values','Clear selection'],f.fields.first.options)
  },[27],[],[32],[],[9],[],->(_f){assert_equal('There are no objects here.',reported.last)},
  [13],[],->(f){assert_equal('No flights: Yes',f.fields.first.options.last)},[27],[],*quit_editor])
MapDesignDriver.new(inputs)
probe.send(:edit,meadows,new_file:false)
assert_equal([],inputs)
assert_equal('Sector centre',probe.send(:meadow_offsets,pe::Terrain::CENTER))
assert_equal('1.2 metres east, 3 metres north',probe.send(:meadow_offsets,pe::Terrain.point(10,-25)))
assert_equal('3 metres south',probe.send(:meadow_offsets,pe::Terrain.point(0,25)))
reported.clear
inputs=[[],[86],[],->(_f){assert_equal('Select a meadow with Tab.',reported.last)},
  [9],[],->(_f){assert_equal('Meadow 1, West',reported.last)},
  [86],[],->(_f){assert_equal('Meadow 1, 4.2 metres west',reported.last)},
  [9],[],->(_f){assert(reported.last.start_with?('Meadow 2, '),'V must preserve the browsing position')},
  [16,9],[],[86],[],->(_f){assert_equal('Meadow 1, 4.2 metres west',reported.last)},*quit_editor]
MapDesignDriver.new(inputs)
probe.send(:edit,meadows,new_file:false)
assert_equal([],inputs)
wide=pe::MapProject.build(name:'Wide',width:1,height:1,metres:20,plots:1)
wide.cells.first['nodes']=[[0,40]]
reported.clear
inputs=[[],[9],[],[86],[],->(_f){assert_equal('Select a meadow with Tab.',reported.last)},
  [9],[],[86],[],->(_f){assert_equal('Meadow 1, 7 metres west',reported.last)},*quit_editor]
MapDesignDriver.new(inputs)
probe.send(:edit,wide,new_file:false)
assert_equal([],inputs)
probe.instance_variable_set(:@project,meadows)
puts 'Meadow positions, axis directions, deposits, sector size and keyboard focus passed.'
puts 'Twenty numbered meadows in both directions, empty sector and current sector and area values passed.'

# Deletion is local even with a rectangle marked. Enter or Escape on
# the default exit choice returns to the same selection.
test_map=pe::MapProject.build(name:'Delete',width:2,height:1,plots:20)
test_map.cells[0]['nodes']=[[0,80]]
original=pe::ProjectBoard.new(test_map).map.plots[0]
remaining=original.dup
remaining.delete_at(6)
reported.clear
inputs=[[],[46],[],[9],[],[46],[],->(_f){
  assert_equal(20,test_map.cells[0]['plots'])
  assert_equal([[0,80]],test_map.cells[0]['nodes'])
}]
7.times { inputs.concat([[9],[]]) }
inputs.concat([->(_f){assert_equal(7,probe.send(:selected_meadow))},[27],[],[27],[],
  ->(_f){assert_equal(7,probe.send(:selected_meadow))},[27],[],[13],[],
  ->(_f){assert_equal(7,probe.send(:selected_meadow))},[46],[],[46],[],
  ->(_f){
    assert_equal(19,test_map.cells[0]['plots'])
    assert_equal(20,test_map.cells[1]['plots'])
    assert_equal(remaining,pe::ProjectBoard.new(test_map).map.plots[0])
    assert_equal(nil,probe.send(:selected_meadow))
    assert_equal(test_map.data,pe::ProjectLibrary.new(program,'alice').open('Delete').data)
  },[9],[],[86],[],
  ->(_f){assert_equal('Meadow 7, '+probe.send(:meadow_offsets,original[7]),reported.last)},
  [17,90],[],->(_f){assert_equal(original,pe::ProjectBoard.new(test_map).map.plots[0])},
  [17,89],[],->(_f){assert_equal(remaining,pe::ProjectBoard.new(test_map).map.plots[0])},
  [192],[],[32],[],[13],[],[16,9],[],[46],[],
  ->(_f){assert_equal(19,test_map.cells[0]['plots'])},[192],[],*quit_editor])
MapDesignDriver.new(inputs)
probe.send(:edit,test_map,new_file:false)
assert_equal([],inputs)
probe.instance_variable_set(:@project,meadows)
puts 'Exit confirmation, targeted Delete, autosave, undo, redo and exploration guard passed.'

project.start_here(1,3,true)
project.start_here(2,2,true)
before=JSON.generate(project.data)
def program.create_sound_from_asset(*args,**options); nil; end
inputs=[[],[84],[],[13],[],->(f){assert(f.fields.first.is_a?(pe::MapGrid) && !f.fields.first.is_a?(pe::DesignGrid),'Test should use the real playfield')},[27],[],*quit_editor]
MapDesignDriver.new(inputs)
editor.send(:edit,project,new_file:false)
assert_equal([],inputs)
assert_equal(before,JSON.generate(project.data))
puts 'Editor preview opened and returned without mutating the project.'

inputs=[[],[13],[],[13],[],
  ->(f){assert(f.fields.first.is_a?(EditBox),'Name field');f.fields.first.set_text('Quarry');assert_equal(14,f.fields.size)},
  [13],[],->(f){assert(f.fields.first.is_a?(pe::DesignGrid),'A fresh map should open at once')},
  [192],[],[9],[],[32],[],[40],[],[32],[],[13],[],
  ->(f){assert_equal([:worker,:infantry],editor.instance_variable_get(:@explorer).kinds)},
  [192],[],*quit_editor,[],[27]]
MapDesignDriver.new(inputs)
editor.show
assert_equal([],inputs)
assert_equal('Quarry',pe::ProjectLibrary.new(program,'alice').open('Quarry').data['name'])
puts 'New project, automatic save and selecting two movement types passed.'

inputs=[[],[13],[],->(f){
    f.fields.first.set_text('Island')
    f.fields[7].set_text('9')
    f.index=6
    f.fields[6].index=pe::Terrain::TYPES.index(:lake)-1
  },[40],[],->(f){assert_equal('0',f.fields[7].text)},
  [38],[],->(f){assert_equal('9',f.fields[7].text)},
  [40],[],[13]]
MapDesignDriver.new(inputs)
island=probe.send(:new_project)
assert_equal([],inputs)
assert_equal(['lake',0],island.cells[0].values_at('type','plots'))

river=pe::MapProject.build(name:'River',width:2,height:1)
river.set_terrain(0,'river')
inputs=[[],[9],[],->(_f){assert_equal('Shore: East, towards B1',reported.last)},
  [13],[],->(f){
    assert_equal(['Terrain: River','Units and buildings: 0','Starting sector: None','High ground: No','No flights: No'],f.fields.first.options)
    f.fields.first.index=1
  },[13],[],->(f){assert_equal(['Add units'],f.fields.first.options)},[27],[],
  [39],[],[9],[],->(_f){assert_equal('Shore: West, towards A1',reported.last)},*quit_editor]
MapDesignDriver.new(inputs)
probe.send(:edit,river,new_file:false)
assert_equal([],inputs)
probe.instance_variable_set(:@project,meadows)
puts 'Tab shores in both directions and water-aware menus passed.'

# Selecting Add units must focus the unit list, never the default owner.
troops=pe::MapProject.build(name:'Transport',width:2,height:1,plots:2)
troops.start_here(1,0,false)
troops.add_deposit(0,[0,80])
troops.cells.first['army']=[[1,'guard',1,100],[2,'archer',5,60],[1,'archer',5,60]]
troops.set_terrain(1,'lake')
initial=JSON.generate(troops.data)
reported.clear
inputs=[[],[13],[],->(f){f.fields.first.index=4},[13],[],[13],[],->(f){
    assert_equal(0,f.index)
    assert_equal('Choose what to add',f.fields[0].header)
    assert_equal('Worker',f.fields[0].options[f.fields[0].index])
    f.fields[0].index=f.fields[0].options.index('Air transport')
  },[9],[],->(f){assert_equal(1,f.index);assert_equal('Count (zero removes the group)',f.fields[1].header)},
  [9],[],->(f){assert_equal(2,f.index);f.fields[2].set_text('78')},
  [9],[],->(f){assert_equal(3,f.index);assert_equal('Owner',f.fields[3].header)},
  [40],[],[13],[],->(_f){assert_equal([2,'air_transport',1,78],troops.cells.first['army'].last)},
  [16,9],[],[16,9],[],[16,9],[],[46],[],->(_f){
    assert_equal(4,troops.cells.first['army'].size,'A shoreline cannot delete troops')
  },[16,9],[],->(_f){assert_equal('Player 2, Air transport 1, 78%',reported.last)},
  [46],[],->(_f){
    assert_equal(initial,JSON.generate(troops.data))
    assert(probe.grid.header.include?('Removed: Player 2, Air transport 1, 78%'),'Missing removal announcement')
    assert_equal(troops.data,pe::ProjectLibrary.new(program,'alice').open('Transport').data)
  },[46],[],[9],[],->(_f){assert_equal('Shore: East, towards B1',reported.last)},
  [17,90],[],->(_f){assert_equal([2,'air_transport',1,78],troops.cells.first['army'].last)},
  [17,89],[],->(_f){assert_equal(initial,JSON.generate(troops.data))}]
# Only the start and deposit are protected. Remove the tower at army index
# zero, then use Tab to identify its new successor before deleting it.
2.times { inputs.concat([[9],[],[46],[],->(_f){assert_equal(initial,JSON.generate(troops.data))}]) }
inputs.concat([[9],[],[46],[],[46],[],->(_f){
    assert_equal([[2,'archer',5,60],[1,'archer',5,60]],troops.cells.first['army'])
  },[9],[],->(_f){assert_equal('Player 2, Archer 5, 60%',reported.last)},
  [46],[],[46],[],->(_f){
    assert_equal([[1,'archer',5,60]],troops.cells.first['army'])
  },[9],[],->(_f){assert_equal('Player 1, Archer 5, 60%',reported.last)},
  [17,90],[],[17,90],[],->(_f){assert_equal(initial,JSON.generate(troops.data))},*quit_editor])
MapDesignDriver.new(inputs)
probe.send(:edit,troops,new_file:false)
assert_equal([],inputs)
probe.instance_variable_set(:@project,meadows)
puts 'Unit-first form, owner last, targeted group removal, autosave, undo and redo passed.'

# A neutral building is distinct from a start preset and from an identical
# building placed separately. Gates also carry the passage to restore.
fort_editor=pe::MapEditor.new(program,account:'Alice')
fort_editor.define_singleton_method(:speak) { |s| reported<<s }
fort=pe::MapProject.build(name:'Fort',width:2,height:1,plots:4)
fort.start_here(1,0,true)
fort.start_here(2,1,true)
fort.set_terrain(0,'cave')
gate=[1,'gate',1,75,1]
hall=[0,'hall',1,100]
fort.cells.first['army']=[hall.dup,hall.dup,gate.dup]
original=JSON.generate(fort.data)
reported.clear
inputs=[[],[9],[],[46],[],->(_f){
    assert_equal(original,JSON.generate(fort.data))
  },[9],[],->(_f){assert_equal('Neutral army 1, Town hall 1',reported.last)},
  [46],[],->(_f){
    assert_equal('Removed: Neutral army 1, Town hall 1',fort_editor.grid.header)
    assert_equal([hall,gate],fort.cells.first['army'])
    assert_equal(fort.data,pe::ProjectLibrary.new(program,'alice').open('Fort').data)
    assert_equal([],fort.barrier_choices(1))
  },[9],[],[9],[],[46],[],->(_f){
    assert_equal([hall],fort.cells.first['army'])
    assert_equal([0],fort.barrier_choices(1))
    assert_equal([1],fort.barrier_choices(0))
  },[17,90],[],->(_f){assert_equal([hall,gate],fort.cells.first['army'])},
  [17,90],[],->(_f){assert_equal(original,JSON.generate(fort.data))},
  [17,89],[],[17,89],[],->(_f){
    assert_equal([hall],pe::ProjectLibrary.new(program,'alice').open('Fort').cells.first['army'])
  },*quit_editor]
MapDesignDriver.new(inputs)
fort_editor.send(:edit,fort,new_file:false)
assert_equal([],inputs)
puts 'Starting preset, neutral buildings, passage release, autosave, undo and redo passed.'

harbour=pe::MapProject.build(name:'Harbour',width:3,height:1)
harbour.cells[2]['army'] << [0,'worker',1,100]
# Enter a second army, bind it to a different cell, then inspect, move,
# disable and undo the rule through native forms.
inputs=[[],[13],[],->(f){f.fields.first.index=4},[13],[],[13],[],
  ->(f){
    assert_equal('Neutral army 2',f.fields[3].options.last)
    f.fields[3].index=3
  },[13],[],[39],[],[13],[],
  ->(f){
    assert_equal('Claim neutral armies: None',f.fields.first.options.last)
    f.fields.first.index=f.fields.first.options.size-1
  },[13],[],->(f){
    assert_equal('Neutral army 2. Units and buildings: 1. Off',f.fields.first.options.last)
    f.fields.first.index=1
  },[13],[],->(f){assert_equal(['First unit to enter B1','Gain a combat advantage','Defeat or convert troops',
    'Destroy buildings','Destroy a specific building','Hold the sector','Off'],f.fields.first.options)},
  [13],[],[9],[],->(_f){
    assert_equal('Claim neutral army 2 here',reported.last)
    assert_equal([[-1,1]],pe::ProjectLibrary.new(program,'alice').open('Harbour').entry_claims)
  }]
[0,1].each do |choice|
  inputs.concat([[37],[],[13],[],->(f){f.fields.first.index=f.fields.first.options.size-1},[13],[],
    ->(f){
      assert_equal('Neutral army 2. Units and buildings: 1. On entering B1',f.fields.first.options.last)
      f.fields.first.index=1
    },[13],[],->(f){f.fields.first.index=choice==0 ? 0 : f.fields.first.options.size-1},[13],[],
    ->(_f){assert_equal(choice==0 ? [[-1,0]] : [],harbour.entry_claims)},
    [17,90],[],[39],[],->(_f){assert_equal([[-1,1]],harbour.entry_claims)}])
end
inputs.concat(quit_editor)
MapDesignDriver.new(inputs)
harbour_editor=pe::MapEditor.new(program,account:'Alice')
harbour_editor.define_singleton_method(:speak) { |s| reported<<s }
harbour_editor.send(:edit,harbour,new_file:true)
assert_equal([],inputs)
harbour.start_here(1,0,true)
harbour.start_here(2,2,true)
trial=harbour.preview
assert_equal('Skirmish. B1. First to enter gains neutral army 2.',harbour_editor.send(:test_objective,trial))
trial.send(:reposition,trial.instance_variable_get(:@owned)[0].values.last,1)
trial.step
assert_equal('Skirmish',harbour_editor.send(:test_objective,trial))
puts 'Neutral army editor: separate army, entry rule, move, remove, undo, autosave and current objective passed.'

# Two gates in the same sector. Move real troops to one and create a
# catapult in the other, inspect both, transfer ownership and release.
posts=pe::MapProject.build(name:'Garrison',width:3,height:1)
posts.cells[1]['army']=[[0,'massive_gate',1,100,0],[0,'massive_gate',1,100,2],[0,'archer',15,80]]
reported.clear
inputs=[[],[39],[],[9],[],->(_f){
    assert(reported.last.include?('Passage to A1'),'Expected Passage to A1')
    assert(reported.last.include?('Posts: 0 of 4'),'Expected Posts: 0 of 4')
  },[13],[],->(f){assert_equal('Move from sector',f.fields.first.options.first)},
  [13],[],[13],[],->(f){assert_equal('4',f.fields.first.text)},[13],[],->(_f){
    assert_equal(11,posts.cells[1]['army'].last[2])
    assert_equal(4,posts.used_posts(posts.cells[1]['army'].first))
  },[9],[],->(_f){assert(reported.last.include?('Passage to C1'),'Expected Passage to C1')},
  [13],[],[40],[],[13],[],->(f){f.fields.first.index=f.fields.first.options.index('Catapult')},[13],[],[13],[],
  ->(_f){assert_equal([['catapult',1,100]],posts.garrison(posts.cells[1]['army'][1]))},
  [13],[],->(f){f.fields.first.index=f.fields.first.options.index { |t| t.start_with?('Owner') }},
  [13],[],->(f){f.fields.first.index=1},[13],[],[13],[],->(f){
    assert(f.fields.first.header.include?('Player 2'),'Expected Player 2')
    assert(f.fields.first.header.include?('Posts: 4 of 4'),'Expected Posts: 4 of 4')
    f.fields.first.index=f.fields.first.options.index('Return to sector')
  },[13],[],[13],[],[13],[],->(_f){assert_equal([2,'catapult',1,100],posts.cells[1]['army'].last)},
  [17,90],[],->(_f){assert_equal(4,posts.used_posts(posts.cells[1]['army'][1]))},*quit_editor]
MapDesignDriver.new(inputs)
fort_editor.send(:edit,posts,new_file:true)
assert_equal([],inputs)
assert_equal(posts.data,pe::ProjectLibrary.new(program,'alice').open('Garrison').data)
puts 'Two distinct gates, real and new troops, release, ownership, focus and undo passed.'

posts.start_here(1,0,true)
posts.start_here(2,2,true)
posts.cells[1]['army'][1][0]=0
configure=->(index,*prompts) do
  steps=[[],[13],[],->(f){ f.fields.first.index=index },[13]]
  prompts.each do |value|
    steps.concat([[],->(f){
      value.is_a?(Integer) ? f.fields.first.index=value : f.fields.first.set_text(value)
    },[13]])
  end
  MapDesignDriver.new(steps)
  fort_editor.send(:edit_claims)
  assert_equal([],steps)
  assert_equal(posts.data,pe::ProjectLibrary.new(program,'alice').open('Garrison').data)
end
configure.call(2,1,'8')
assert_equal([[0,1,'troops_count',8]],posts.entry_claims)
assert(fort_editor.send(:test_objective,posts.preview).include?('Progress: 0 of 8'),'Missing exact threshold')
configure.call(3,0,'50')
assert_equal([[0,1,'buildings_percent',50]],posts.entry_claims)
configure.call(1,'165')
assert_equal([[0,1,'power',165]],posts.entry_claims)
configure.call(4,1)
assert_equal([[0,1,'building',posts.cells[1]['army'][1].dig(5,'key')]],posts.entry_claims)
assert(fort_editor.send(:test_objective,posts.preview).include?('Passage to C1'),'Wrong gate')
configure.call(5,'15')
assert_equal([[0,1,'hold',15]],posts.entry_claims)
assert_equal(nil,posts.cells[1]['army'][1].dig(5,'key'))
assert(fort_editor.send(:test_objective,posts.preview).include?('Progress: 0 of 15'),'Missing hold progress')
puts 'Editor conditions and exact count, gate identity and current F9 progress passed.'

Thread.current[:game_room_test_runtime]=old_runtime
%w[en pl cs es ru].each do |language|
  GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>language})
  opts=game.option_definitions.first.choices
  assert_equal('design',opts.last.value)
  if language=='pl'
    assert_equal('Utrzymaj sektor',fort_editor.send(:claim_types,1)[:hold])
    assert(fort_editor.send(:army_label,posts.cells[1]['army'].first).include?('posterunki: 4 z 4'),'Missing garrison')
    island=pe::MapProject.build(name:'Island',width:3,height:3,paths:false)
    coast=pe::MapEditor.new(program,account:'Alice')
    coast.instance_variable_set(:@project,island)
    coast.instance_variable_set(:@grid,pe::DesignGrid.new(3,3,header:'',y:1,quiet:true))
    coast.grid.x=1
    [[5,'Brzeg na wschód'],[3,'Brzegi na wschód i zachód'],
     [1,'Brzegi na północ, wschód i zachód'],[7,'Brzegi na północ, wschód, południe i zachód']].each do |s,phrase|
      island.set_terrain(s,'lake')
      assert_equal('Brak przejść lądowych. '+phrase,coast.send(:description).split('. ').last(2).join('. '))
    end
    [3,5].each { |s| island.set_terrain(s,'plain') }
    assert_equal('Brzegi na północ i południe',coast.send(:description).split('. ').last)
    island.cells[4]['east']='path'
    assert(!coast.send(:description).include?('Brzeg'),'A land exit keeps the normal compact summary')
    assert_equal(2,coast.send(:objects).count { |r| r.text.match?(/\ABrzeg[ :]/) })
    inputs=[[],[13],[],->(f){
      assert_equal('Ustaw, co chcesz dodać',f.fields.first.header)
      assert_equal('Właściciel',f.fields[3].header)
      assert_equal('Robotnik',f.fields.first.options.first)
      assert(SpeechOutput.calls.last.first.include?('Ustaw, co chcesz dodać') && SpeechOutput.calls.last.first.include?('Robotnik'),
        'The heading and current unit should be in the same focus announcement')
    },[27]]
    MapDesignDriver.new(inputs)
    coast.send(:edit_army)
    assert_equal([],inputs)
    assert_equal([],island.cells[4]['army'])
    island.claim_on_entry(0,4)
    assert_equal('Tu przejmiesz neutralną armię 1',coast.send(:objects).first.text)
    assert_equal('Neutralna armia 1',coast.send(:sector_value,:claims,4))
    assert_equal('Projektowanie mapy',opts.last.label)
    assert_equal('Jaskinia',editor.send(:label,:cave))
    assert_equal('Most',editor.send(:label,:bridge))
    probe.grid.x=0
    assert_equal('Łąka',probe.send(:label,:meadow))
    assert_equal('Środek sektora',probe.send(:meadow_offsets,pe::Terrain::CENTER))
    assert_equal('3 metry na zachód, 2,9 metra na południe',probe.send(:meadow_offsets,pe::Terrain.point(-25,24)))
    assert_equal('1 metr na północ',probe.send(:meadow_offsets,pe::Terrain.point(0,-8)))
    assert_equal('5 metrów na wschód',probe.send(:meadow_offsets,pe::Terrain.point(42,0)))
    assert_equal('Łąka 1, '+probe.send(:sector_direction,pe::ProjectBoard.new(meadows).map.plots[0][0]),
      probe.send(:meadow_description,1))
    headings=probe.send(:expedition_lists,kinds).first
    assert_equal(['Jednostki piesze','Jednostki pływające','Jednostki latające'],headings.options)
    assert_equal(['Teren: Łąki','Zakaz przelotu: Nie'],probe.send(:sector_options,{terrain:'Teren',flight:'Zakaz przelotu'}))
  end
  inputs=[[],[27]]
  MapDesignDriver.new(inputs)
  config=game.normalize_options({'mode'=>'design'})
  assert_equal(nil,game.build_table_preparation(program).prepare(config),'A design must not create a room')
  assert_equal([],inputs)
  assert_equal(game.default_options,game.build_table_preparation(program).prepare(game.default_options))
end
puts 'All five languages, editor entry and returning without a table passed.'

# Opening the editor under the same name again does not grant an old
# form permission to write on behalf of the new login.
stale=pe::MapEditor.new(program,account:'Alice')
require_relative '../../../lib/power_empires/campaign_screen'
mission=pe::CampaignScreen.new(program,account:'Alice',choose:->(*) { raise 'Private mission list reopened after sign-in' })
stale.instance_variable_set(:@project,pe::MapProject.build(name:'Expired'))
def Session.token; 'new-editor-visit'; end
mission.show
assert(!stale.send(:save),'An expired editor wrote another visit’s project')
assert(!pe::ProjectLibrary.new(program,'Alice').projects.key?('Expired'),'Project appeared after a second login')
