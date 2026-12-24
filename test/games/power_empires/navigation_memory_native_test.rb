# frozen_string_literal: true
require_relative '../../support/duck_challenge_native'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/scenarios'
require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../../lib/power_empires/match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(**r::Scenarios.skirmish('js10',5,seed:2145942265))
seat=r::Seat.new(w,0)
seat.define_singleton_method(:survey) { |s| w.survey(0,s,omniscient:true) }
speech=[]
ui=r::Playfield.new(seat,announce:->(s){speech<<s},choose:->(*){nil},objective:->{''},confirm:->(*){true})
view=ui.instance_variable_get(:@view)
board=w.instance_variable_get(:@board)
f2=board.number('f2'); f1=board.number('f1')
view.goto(f2)
ui.grid.jump_to(f2%seat.width,f2/seat.width)
assert_equal('F2',ui.grid.coordinate_label)
assert_equal(0,ui.pan_steps(0,-1,1),'The south passage became an imaginary north wrap')
assert_equal('Edge of the map.',speech.last)
assert_equal(1,ui.pan_steps(0,1,1),'The real south passage disappeared')
assert_equal(0,ui.pan_steps(1,0,1),'F2 has no direct land passage to G2')
assert_equal('No land passage to G2.',speech.last)

remembered=seat.survey(f2).merge(visibility: :remembered)
remembered[:exits]=remembered[:exits].map { |to,k,_| [to,k,false] }
seat.define_singleton_method(:survey) { |_| remembered }
assert_equal(0,ui.pan_steps(1,0,1),'Remembered geography stopped blocking the missing passage')
assert_equal(1,ui.pan_steps(0,1,1),'An old wall report was treated as permanent geography')
remembered[:fresh_exits]=remembered[:exits].map(&:first)
assert_equal(0,ui.pan_steps(0,1,1),'A freshly observed gate was ignored from the remembered end')
remembered.delete(:fresh_exits)

# Native arrow processing, including the control override, must not wrap a
# two-row board through the opposite direction's ordinary passage.
driver=DuckChallengeNativeDriver.new
form=GameRoomUI::Form.new([ui.grid],quiet:true)
driver.frame(form,[]);driver.frame(form,driver.tap(38))
assert_equal('F2',ui.grid.coordinate_label)
driver.frame(form,[]);driver.frame(form,driver.tap(38,modifiers:[17]))
assert_equal('F2',ui.grid.coordinate_label)

# Genuine wrap passages remain distinct from the ordinary vertical edge.
map=r::Terrain.new(3,2,types:[:plain]*6,passages:[[0,3,:path,true],[1,4,:path,false]])
assert_equal([3],map.wrapped_exits(0))
assert_equal([],map.wrapped_exits(1))
assert_equal([3],map.wrap_only_exits(0))
assert_equal([],map.wrap_only_exits(1))

# Remote cache contains only previously disclosed geography; querying it
# must not move the network subscription or retain enemy/wall information.
remote=r::RemoteSeat.allocate
remote.instance_variable_set(:@navigation_memory,{})
remote.instance_variable_set(:@sector,f2)
remote.instance_variable_set(:@seen,remembered.merge(counts:{[1,:dragon]=>20}))
remote.send(:remember_navigation)
remote.instance_variable_set(:@sector,f1)
remote.instance_variable_set(:@seen,nil)
cached=remote.navigation_survey(f2)
assert_equal(f1,remote.instance_variable_get(:@sector))
assert_equal(nil,cached[:counts])
assert(cached[:exits].all? { |row| row[2] },'Remote navigation retained an old dynamic blockage')
assert_equal(:unknown,remote.navigation_survey(0)[:visibility])

# Exercise the real wire projection and decoder when remembered contacts
# require several pages. Only page zero carries the static geography.
memory=remembered.merge(fresh_exits:remembered[:exits].map(&:first),last_contacts:r::World::TROOPS.keys.first(10).to_h { |kind| [[1,kind],1] })
memory[:shores]=[f2-1]
w.define_singleton_method(:survey) { |*_,**_| memory }
game=r::Match.new(w,%w[A B C D E])
remote.instance_variable_set(:@width,seat.width)
remote.instance_variable_set(:@height,seat.height)
remote.instance_variable_set(:@sector,f2)
remote.instance_variable_set(:@sector_page,0)
remote.instance_variable_set(:@seen,nil)
remote.instance_variable_set(:@next,{})
remote.instance_variable_set(:@revision,0)
remote.instance_variable_set(:@clock,->{0.0})
first_page=JSON.parse(JSON.generate(game.send(:sector_projection,0,sector:f2,page:0)))
pages=[first_page]+(1..first_page['last']).map { |page| JSON.parse(JSON.generate(game.send(:sector_projection,0,sector:f2,page:page))) }
assert(first_page['last'].positive?,'Remembered contacts must span multiple pages')
assert(!pages.last.key?('exits'),'Fixture must exercise an exits-free continuation page')
pages.each { |page| remote.send(:apply_sector_page,[f2,page['page']],page) }
decoded=remote.navigation_survey(f2)
assert_equal(remembered[:exits],decoded[:exits],'Continuation page erased remembered geography')
assert_equal(10,decoded[:last_contacts].size)
assert_equal(memory[:shores],decoded[:shores],'Continuation page erased remembered shores')
assert_equal(memory[:fresh_exits],decoded[:fresh_exits],'Continuation page erased fresh boundary observation')
remote.instance_variable_set(:@sector,f1)
remote.instance_variable_set(:@seen,nil)
assert_equal(remembered[:exits].map(&:first),remote.navigation_survey(f2)[:exits].map(&:first))
assert_equal(nil,remote.navigation_survey(f2)[:fresh_exits],'Old cached geography retained a fresh dynamic boundary')

# Choose one of two remembered beaches by keyboard. An enemy who arrives
# after the scout has left must not appear in the object list.
map=r::Terrain.new(7,3,types:[:plain]*7+[:sea]*7+[:plain]*7,passages:[])
w=r::World.new(map:map,starts:[0,6],deposits:{})
boat=w.send(:lent_unit,0,:destroyer,10)
w.send(:reposition,boat,7)
enemy=w.send(:lent_unit,1,:boat,10)
seat=r::Seat.new(w,0)
assert_equal(:remembered,seat.survey(10)[:visibility])
assert_equal(:no_target,seat.order(:contextual,[boat.id],[10,0,2,enemy.id]))
ui=r::Playfield.new(seat,announce:->(s){speech<<s},choose:->(*){nil},objective:->{''},confirm:->(*){true})
view=ui.instance_variable_get(:@view)
view.directory_select([boat.id])
view.goto(10)
ui.grid.jump_to(3,1)
assert_equal([[:shore,3],[:shore,17]],ui.send(:objects_here).map(&:first).sort)
form=GameRoomUI::Form.new([ui.grid],quiet:true)
form.extend(r::MapTabRouting)
form.instance_variable_set(:@wait,true)
form.focus
driver.frame(form,[]);driver.frame(form,driver.tap(9))
first=view.object
assert(speech.last.start_with?('Shore: '),"Tab did not read the remembered shore: #{speech.last(3)} #{first.inspect}")
driver.frame(form,[]);driver.frame(form,driver.tap(9,modifiers:[16]))
assert(first!=view.object,'Shift+Tab did not switch shores')
to=view.object.last.last
assert_equal(10,view.object.first)
driver.frame(form,[]);driver.frame(form,driver.tap(8))
assert_equal([:position,10,r::Terrain.point(0,to==3 ? -48 : 48)],boat.order)
puts 'JS10: correct north/south, permanent geography memory, transient wall memory, native and remote navigation.'
