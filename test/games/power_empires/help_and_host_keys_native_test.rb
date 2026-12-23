# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/spectator_field'
require EltenTestHost.file('src/eapi/quickactions.rb')
include GameRoomTest::Assertions

# Real host dispatch and controls, without invoking the feed composer or
# persisting volume settings. Unowned host actions retain their identities.
qa=EltenAPI::QuickActions
feed=qa::QuickAction.new(:feed,'Feed',[],4)
voice=qa::QuickAction.new(:srsapi,'Voice',[],-1)
qa.class_variable_set(:@@actions,[feed,voice])
qa.class_variable_set(:@@hotkey_actions,nil)
GameRoomUI.install_hotkeys
volume=[]
program=Object.new
program.define_singleton_method(:switch_to_invited_table) { raise 'Map keys opened invitations' }
program.define_singleton_method(:adjust_game_room_volume) { |key,**_| volume<<key }
land=GameRoomPowerEmpires::Terrain.new(2,1,types:[:plain,:plain],passages:[[0,1]])
world=GameRoomPowerEmpires::World.new(map:land,starts:[0,1],deposits:{0=>[50,50],1=>[50,50]})
seat=GameRoomPowerEmpires::Seat.new(world,0)
said=[]
field=GameRoomPowerEmpires::Playfield.new(seat,announce:->(s){said<<s},choose:->(*_){nil},objective:->{'Objective'},confirm:->(_){true})
grid=field.grid
driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
chat=EditBox.new('Chat',text:'draft')
root=GameRoomUI::Form.new([grid,chat],program:program,quiet:true)
root.extend(GameRoomPowerEmpires::MapTabRouting)
root.game_room_background_help_enabled=true
root.instance_variable_set(:@wait,true)
root.instance_variable_set(:@game_room_waiting,true)
driver.root=root
press=->(*keys) do
  driver.keys=[keys,[]]
  2.times do
    driver.tick(root)
    active=root.game_room_background_help_form || root
    $activecontrols=[active,active.fields[active.index]]
    root.send(:process_quick_action_hotkeys)
    root.update
  end
end

assert_equal([feed],qa.hotkey_actions(4),'Power Empires swallowed the host feed action')
assert_equal([voice],qa.hotkey_actions(-1),'Power Empires swallowed the host voice switch')
press.call(113)
press.call(114)
press.call(16,113)
press.call(16,114)
assert_equal([2,3,-2,-3],volume,'F2/F3 and Shift variants must use PG volume controls')
assert(!said.any? { |s| s.start_with?('Battle time:') },'Volume also read the battle clock')
assert_equal(0,root.index)

# F4 stays a host action. Exercise the map's own update separately so the
# regression never opens or sends a real feed entry.
driver.keys=[[115],[]]
2.times { driver.tick(root); root.update }
assert_equal(0,root.index,'F4 still changed the map focus')
cancelled_alt=0
cancel=root.method(:cancel_pending_alt_menu)
root.define_singleton_method(:cancel_pending_alt_menu) { cancelled_alt+=1;cancel.call }
press.call(18,77)
assert_equal(1,root.index,'Alt+M did not leave the map')
press.call(18,77)
assert_equal(0,root.index,'Alt+M did not return from chat')
assert_equal(2,cancelled_alt,'Alt+M left the host Alt menu armed')
press.call(18,114)
assert(said.last.start_with?('Battle time:'),'Alt+F3 did not read the clock')
assert_equal([2,3,-2,-3],volume,'Alt+F3 also changed PG volume')

ticks=0
root.add_timer(FormTimer.new(0,repeat:true){ ticks+=1 })
before=field.cursor_sector
press.call(112)
help=root.game_room_background_help_form
assert(help && help.fields.first.is_a?(GameRoomUI::HelpText),'F1 did not open standard PG help')
lines=help.fields.first.text.split("\n")
assert_equal(lines.uniq,lines,'Repeated shortcuts in F1 help')
assert(lines.any? { |s| s.start_with?('F2: lower') },'Shared PG volume help missing')
assert(lines.any? { |s| s.start_with?('Alt+P,') },'Missing local vehicle groups in map help')
assert(lines.any? { |s| s.start_with?('Alt+Shift+P,') },'Missing global vehicle groups in map help')
assert(lines.any? { |s| s.include?('Repeat within 0.7 seconds') },'Missing subgroup timing in map help')
assert(lines.none? { |s| s.start_with?('F1 / Shift+F1 / F2:') },'Obsolete RTS help keys advertised')
assert(lines.none? { |s| s.start_with?('Ctrl+J,') },'Map help advertises the conflicting invitation shortcut')
press.call(40)
assert(help.fields.first.index.positive?,'Arrows did not navigate the help text')
assert_equal(before,field.cursor_sector,'Reading help moved the map')
assert(ticks>=4,'Help stopped the game timer')
press.call(112)
assert_equal(help,root.game_room_background_help_form,'Repeated F1 nested the help window')
sequence=seat.summary[:sequence]
press.call(13)
assert(!root.game_room_background_help?,'Enter did not close help')
assert_equal(sequence,seat.summary[:sequence],'Closing help issued a game order')
assert_equal(0,root.index)
press.call(112)
press.call(27)
assert(!root.game_room_background_help?,'Escape did not close help')
root.index=1
press.call(113)
assert_equal(2,volume.last,'PG volume stopped working in chat')
assert_equal('draft',chat.text,'Shared shortcuts changed the chat draft')
press.call(112)
assert(root.game_room_background_help_form.fields.first.text.include?('Alt+M,'),'Chat help omits the return to map')
assert(root.game_room_background_help_form.fields.first.text.include?('Ctrl+J,'),'Chat help lost the invitation shortcut')
press.call(27)

observer=GameRoomPowerEmpires::SpectatorField.new(seat,announce:->(s){said<<s},choose:->(*_){nil},objective:->{'Objective'},confirm:->(_){true})
root.fields[0]=observer.grid
root.index=0
press.call(113)
press.call(114)
assert_equal([2,3],volume.last(2),'Observer intercepted PG volume')
press.call(18,114)
assert(said.last.start_with?('Battle time:'),'Observer clock binding differs from the player')
press.call(112)
observer_help=root.game_room_background_help_form
assert(observer_help.fields.first.is_a?(GameRoomUI::HelpText),'Observer has custom F1 help')
assert(observer_help.fields.first.text.include?('Alt+M,'),'Observer help omits the return to table')
press.call(18,77)
assert_equal(observer_help,root.game_room_background_help_form,'Map shortcut stole focus from help')
assert_equal(0,root.index)
press.call(27)
press.call(18,77)
assert_equal(1,root.index,'Observer cannot switch to chat')
assert_equal([feed],qa.hotkey_actions(4),'Feed action lost after visiting help/chat')
puts 'Native RTS help and host keys: PG help, volume, host action ownership, timers, focus and safe dismissal passed.'
