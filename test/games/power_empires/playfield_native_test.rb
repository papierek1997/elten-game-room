# encoding: UTF-8
# frozen_string_literal: true
require_relative '../../support/background_help_native'
require EltenTestHost.file('src/ui/controls/grid_box.rb')
Object.send(:remove_const,:GridBox) if defined?(GridBox) && GridBox!=EltenAPI::Controls::GridBox
GridBox=EltenAPI::Controls::GridBox unless defined?(GridBox)
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/scenarios'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

world=GameRoomPowerEmpires::World.new(**GameRoomPowerEmpires::Scenarios.skirmish(:crossroads,2))
seat=GameRoomPowerEmpires::Seat.new(world,0)
words=[]
field=GameRoomPowerEmpires::Playfield.new(seat,announce:->(s){words<<s},objective:-> {''},
  choose:->(*_){nil},confirm:->(_){false})
grid=field.grid
field.dispatch(:inspect)
detail=words.pop
assert_equal(1,detail.scan('Worker').length,detail)
assert_equal(1,detail.scan('Timber').length,detail)
assert(detail.include?('Your units:') && detail.include?('Gold deposit:') && !detail.include?('Friendly'),detail)
# A table rebuilds its phase-dependent shortcuts on every wait, whether the
# map still has focus or not. Its real W/E/etc. bindings belong to the field.
2.times { GameRoomContextHelp.replace([grid],[],source: :game) }
[:f1,:rules].each do |where|
  rows=where==:f1 ? GameRoomContextHelp.field_tips(grid) : GameRoomContextHelp.game_field_tips([grid])
  ['Enter','Shift+Enter','W / Shift+W','E / Shift+E','Tab / Shift+Tab','Backspace','Shift+K','Shift+Home','Ctrl+6–9'].each do |key|
    assert_equal(1,rows.count { |line| line.start_with?(key+',') },"Missing or duplicated #{key} in #{where}")
  end
  assert(rows.include?('Arrows: explore one sector.'),"Missing arrow navigation in #{where}")
end
driver=BackgroundHelpNativeDriver.new
root=Object.new
root.instance_variable_set(:@wait,true)
driver.root=root
press=->(*keys) do
  driver.keys=[keys,[]]
  2.times { driver.tick(root);grid.update }
end
press.call(39)
assert_equal(1,grid.x)
assert(SpeechOutput.calls.last.first.include?('B1'),'Arrows must read the destination')
SpeechOutput.reset
press.call(69)
assert_equal('Worker 1. A1. Idle',words.last)
assert(SpeechOutput.calls.none? { |line,*| line.include?('A1') },'Native navigation interrupted the selection')
press.call(69)
assert_equal('Worker 2. A1. Idle',words.last)
press.call(17,54)
assert_equal('Group 6 saved.',words.last)
field.dispatch(:clear)
press.call(54)
assert_equal('Worker 2. A1. Idle',words.last)
assert_equal(1,field.cursor_sector,'Recalling the unit must leave the ear and cursor at B1')
press.call(32)
assert_equal(0,field.cursor_sector,'Space deliberately returns to the unit at A1')
press.call(39)
press.call(77)
press.call(40)
press.call(16,77)
assert_equal([:move,1,1,16],seat.roster[2].last)
press.call(32)
assert(words.last.include?('Last waypoint: B2'),'Space should report the final waypoint')
field.dispatch(:stop)
assert_equal(nil,seat.roster[2].last)

# The native grid normally consumes arrows itself. In close-up these keys
# must move the ear, not pan to another sector or issue a unit order.
press.call(36)
where=field.cursor_sector
press.call(119)
assert(words.last.include?('A1. Centre.'),'Zoom must introduce the centre and its contents')
press.call(39)
press.call(38)
assert(words.last.include?('A1. Northeast.'),'Zoom must locate the inspected part of the square')
assert_equal(where,field.cursor_sector)
assert_equal(nil,seat.roster[2].last)
press.call(77)
spot=GameRoomPowerEmpires::Terrain.point(33,-33)
assert_equal([:position,where,spot],seat.roster[2].last)
assert(seat.owned_point(3)!=spot,'M must not move a worker in the input handler')
world.step
assert(seat.owned_point(3)!=spot,'Close-up orders teleported a worker across the sector')
# Moving is not itself an order to start or stop automatic gathering.
assert_equal(:ok,seat.order(:auto_gather,[3],false))
80.times { world.step }
assert_equal(spot,seat.owned_point(3))
assert_equal(nil,seat.roster[2].last)
press.call(119)
press.call(39)
assert_equal(where+1,field.cursor_sector)
press.call(40)

# A delayed guest view: read the new coordinate straight away, then only
# the terrain actually under the cursor. Never replay a covered/stale tile.
pending=true
rev=0
orig=seat.method(:survey)
seat.define_singleton_method(:survey) { |s| pending ? {visibility: :loading} : orig.call(s) }
seat.define_singleton_method(:revision) { rev }
seat.define_singleton_method(:take_receipts) { [] }
seat.define_singleton_method(:take_notices) { [] }
seat.define_singleton_method(:notice_tick) { 0 }
SpeechOutput.reset;words.clear
press.call(37)
press.call(38)
assert_equal(%w[A2 A1],SpeechOutput.calls.map(&:first))
pending=false;rev+=1
2.times { field.remote_frame }
entry='Plain. Your units: Town hall, Worker: 3. Gold. Timber'
assert_equal([entry],words)
pending=true
press.call(39)
field.remote_frame(audible:false)
pending=false;rev+=1
field.remote_frame
assert_equal([entry],words)
outgoing=field.navigation
replacement=GameRoomPowerEmpires::Playfield.new(seat,announce:->(s){words<<s},objective:-> {''},
  choose:->(*_){nil},confirm:->(_){false})
replacement.resume_navigation(outgoing)
assert_equal(field.cursor_sector,replacement.cursor_sector)
assert_equal(field.navigation.first,replacement.navigation.first)
replacement.dispatch(:clear)
replacement.dispatch(:group6)
assert_equal('Worker 2. A1. Idle',words.last)

# A guest pressed R on an uncached building: once data arrives, present one
# choice, not an unsolicited build and not a demand to press R again.
waiting=true
factory=seat.method(:factory)
seat.define_singleton_method(:awaiting?) { waiting }
seat.define_singleton_method(:factory) { |id| waiting ? nil : factory.call(id) }
menus=[]
picker=GameRoomPowerEmpires::Playfield.new(seat,announce:->(_){},objective:-> {''},
  choose:->(_,labels){menus<<labels;nil},confirm:->(_){false})
$activecontrols=[picker.grid]
picker.dispatch(:buildings)
picker.dispatch(:production)
assert_equal([],menus)
waiting=false
2.times { picker.remote_frame }
assert_equal(1,menus.size)
assert(menus.first.any? { |label| label.include?('Worker') },'R must open the actual training choices')
waiting=true
picker.dispatch(:production)
picker.remote_frame(audible:false)
waiting=false
picker.remote_frame
assert_equal(1,menus.size)
puts 'RTS native GridBox: one voice for selection, arrows, groups, waypoints, latest guest terrain and background silence passed.'

# After the confirmed result the live field is disposed. A form refresh
# (history, chat, roster) must not resurrect the temporary connection label.
require_relative '../../../lib/game_surfaces/specifications'
require_relative '../../../lib/power_empires/client'
result=Struct.new(:state) { def finished?; true; end }
[false,true].each do |interrupted|
  game=Object.new
  game.define_singleton_method(:result_text) { |_| 'Blue won the game. Reason for victory: Red capitulated.' }
  client=GameRoomPowerEmpires::Client.new(Object.new,game)
  spec=GameSurfaces::BattleMapSpec.new
  client.bind_surface_spec(spec)
  assert_equal('Connecting to the battlefield.',spec.control.text)
  replay=result.new({interrupted:interrupted})
  client.before_wait(replay,'Blue')
  assert(client.refresh_due?,'Result did not request a first field refresh')
  client.bind_surface_spec(spec)
  final=spec.control
  assert_equal(interrupted ? 'The battle was interrupted. No winner was declared.' : 'Blue won the game. Reason for victory: Red capitulated.',final.text)
  client.before_wait(replay,'Blue')
  client.bind_surface_spec(spec)
  assert(final.equal?(spec.control) && !client.refresh_due?,'A settled result replaced the field again')
end

allow=false
prompts=[]
testmap=GameRoomPowerEmpires::World.new(**GameRoomPowerEmpires::Scenarios.skirmish(:crossroads,2))
forfeit=GameRoomPowerEmpires::Playfield.new(GameRoomPowerEmpires::Seat.new(testmap,0),announce:->(_){},objective:->{''},
  choose:->(*_){nil},confirm:->(q){prompts<<q;allow},skirmish:true)
forfeit.dispatch(:resign)
assert(!testmap.roster(0).empty?,'Declining must leave the whole army intact')
allow=true
forfeit.dispatch(:resign)
assert_equal(['Withdraw your army from this battle?']*2,prompts)
testmap.step
assert_equal(1,testmap.outcome)

# Inspecting objects or the tech reference is not an order. Backspace acts
# only on the named target; real modifier keys select distinct destinations.
land=GameRoomPowerEmpires::Terrain.new(8,1,types:[:plain]*8,passages:(0..6).map { |i| [i,i+1] })
simulation=GameRoomPowerEmpires::World.new(map:land,starts:[0,7],deposits:{0=>[12,8],1=>[8,0],7=>[99,1]})
own=GameRoomPowerEmpires::Seat.new(simulation,0)
speech=[]; screens=[]
ui=GameRoomPowerEmpires::Playfield.new(own,announce:->(m){speech<<m},objective:->{''},
  choose:->(heading,items){screens<<[heading,items];items.index('Barracks')},confirm:->(_){false})
grid=ui.grid
$activecontrols=[grid]
press.call(69);press.call(9)
assert_equal('Gold deposit: 12.',speech.last)
press.call(9)
assert_equal('Timber: 8.',speech.last)
press.call(16,9)
assert_equal('Gold deposit: 12.',speech.last)
assert_equal(0,own.summary[:sequence])
press.call(8)
assert_equal(1,own.summary[:sequence])
assert_equal(:gather,ui.instance_variable_get(:@view).selection[0][5][0])
press.call(16,75)
assert_equal('Costs and requirements',screens.last[0])
assert(speech.last.include?('Gold: 7. Timber: 9.'),'The preview reported a different cost than construction')
assert_equal(1,own.summary[:sequence])
press.call(16,34)
assert_equal(1,ui.cursor_sector)
press.call(16,33)
assert_equal(0,ui.cursor_sector)
press.call(17,34)
assert_equal('No matching sector.',speech.last,'Do not navigate to enemies behind the fog')
press.call(18,34)
assert_equal(:unknown,own.survey(ui.cursor_sector)[:visibility])
assert_equal(1,own.summary[:sequence])
press.call(32);press.call(39);press.call(77);press.call(16,36)
assert(speech.last.start_with?('Following Worker'),'Shift+Home did not begin tracking the selected worker')
before_follow=speech.length
80.times { simulation.step;ui.follow_frame }
assert_equal(1,ui.cursor_sector)
assert_equal(1,speech.drop(before_follow).count { |msg| msg.start_with?('B1. ') },'Announce a sector and its contents once when following')
press.call(37)
ui.follow_frame
assert_equal(0,ui.cursor_sector,'Manual exploration must release the listener')
assert_equal(2,own.summary[:sequence])
press.call(8)
assert_equal(3,own.summary[:sequence],'Default order on an empty target must move the selection')
press.call(17,16,9)
assert(speech.last.include?('B1'),'The previous useful target is the passage')
press.call(8)
assert_equal(0,ui.cursor_sector,'Giving a default order must not move the listener')
assert_equal(4,own.summary[:sequence],'Backspace must order the selected unit to block the passage')
assert(own.roster.any? { |r| r[5]&.first==:block },'An exit order must not be turned into an ordinary move')
press.call(37);press.call(32);press.call(16,36)
# A manual arrow must release follow even against the edge of the board.
press.call(38)
assert_equal(nil,ui.instance_variable_get(:@following))

short=GameRoomPowerEmpires::World.new(map:land,starts:[0,7],deposits:{0=>[2,20]})
farmer=GameRoomPowerEmpires::Seat.new(short,0)
field2=GameRoomPowerEmpires::Playfield.new(farmer,announce:->(m){speech<<m},objective:->{''},choose:->(*_){nil},confirm:->(_){false})
grid=field2.grid
$activecontrols=[grid]
press.call(69);press.call(9);press.call(8)
60.times { short.step }
assert_equal(0,farmer.survey(0)[:deposits].first)
press.call(8)
assert_equal('That object is no longer here.',speech.last)
assert_equal(1,farmer.summary[:sequence],'A depleted goldmine must not silently assign the worker to timber instead')

# Verify discovery and the explicit V readout in the game's Polish locale.
GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>'pl'})
sky=GameRoomPowerEmpires::World.new(**GameRoomPowerEmpires::Scenarios.skirmish(:crossroads,2))
d=sky.send(:lent_unit,0,:dragon,0)
bank=sky.instance_variable_get(:@economies).first
bank.change_capacity(bank.occupied-bank.capacity)
skyseat=GameRoomPowerEmpires::Seat.new(sky,0)
driver=BackgroundHelpNativeDriver.new
driver.root=root
field=GameRoomPowerEmpires::Playfield.new(skyseat,announce:->(s){words<<s},objective:-> {''},
  choose:->(*_){nil},confirm:->(_){false})
grid=field.grid
$activecontrols=[grid]
view=field.instance_variable_get(:@view)
view.select_one(d.id)
[[0,'Młody smok',3],[1440,'Dorosły smok',3],[3600,'Dorosły smok',3],[3604,'Wielki smok',4],[14400,'Legendarny smok',4]].each do |tick,title,places|
  bank.change_capacity(1) if tick==3604
  (tick-sky.tick).times { sky.step }
  row=view.selection.first
  assert(field.send(:unit_line,row).start_with?(title+' 1,'),'Missing dragon age in browsing')
  press.call(86)
  assert(words.last.include?(title) && !words.last.include?('Miejsca:'),words.last)
  assert_equal(tick==3600,words.last.include?('Wzrost wstrzymany.'))
end
