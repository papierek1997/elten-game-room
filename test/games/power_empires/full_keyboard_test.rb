# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

pe=GameRoomPowerEmpires
land=pe::Terrain.new(6,1,types:[:plain]*6,passages:[[0,1],[1,2],[3,4],[4,5]])
world=pe::World.new(map:land,starts:[0,5],deposits:{0=>[99,99],5=>[99,99]})
seat=pe::Seat.new(world,0)
said=[]
field=pe::Playfield.new(seat,announce:->(s){said<<s},objective:->{ 'Objective.' },choose:->(*_){nil},confirm:->(_){true})
grid=field.grid
driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
chat=EditBox.new('Chat')
players=ListBox.new(['Alice','Bob'],header:'Players')
leave=Button.new('Leave')
called=0
leave.on(:press){called+=1}
form=GameRoomUI::Form.new([grid,chat,players,leave],program:Object.new,quiet:true)
form.extend(pe::MapTabRouting)
form.cancel_button=leave
form.instance_variable_set(:@wait,true)
driver.root=form
press=->(*keys) do
  driver.keys=[keys,[]]
  2.times { driver.tick(form); form.update }
end
view=field.instance_variable_get(:@view)
n=-> {seat.summary[:sequence]}
press.call(17,69)
workers=seat.roster.select { |r| pe::World::WORKERS.include?(r[1]) }.map(&:first)
assert_equal(workers,view.selection.map(&:first))
press.call(69)
assert_equal(1,view.selection.size)
press.call(17,9)
assert_equal(0,form.index)
assert(said.last.include?('deposit'),'Ctrl+Tab did not identify a useful target')
press.call(17,16,9)
assert(said.last.include?('B1'),'Ctrl+Shift+Tab did not select the previous useful target')
assert_equal(0,n.call)
press.call(65)
# This scenario tests modified Enter and queueing. Worker menu traversal has
# its own native regression; keep this driver's finite input budget unchanged.
50.times do
  break if field.instance_variable_get(:@chosen_order)&.first==:move
  field.dispatch(:next_order)
end
assert_equal(:move,field.instance_variable_get(:@chosen_order)&.first,'Worker movement is reachable after construction and work')
press.call(39)
press.call(17,13)
assert_equal(1,n.call,'Ctrl+Enter issued no order, or issued it twice')
assert_equal(:move,view.selection[0][5][0])
press.call(18,82)
press.call(39)
press.call(17,16,13)
assert_equal(2,n.call,'Ctrl+Shift+Enter did not submit the selected order')
assert_equal(1,world.instance_variable_get(:@order_queues).values.first.size)
press.call(65)
press.call(16,65)
press.call(27)
assert_equal(nil,field.instance_variable_get(:@chosen_order))
assert_equal(0,called,'Escape closed the table while cancelling an order')
press.call(17,65)
assert_equal(:unavailable_plan,field.instance_variable_get(:@chosen_order)[0])
press.call(13)
assert_equal(2,n.call,'An unavailable plan was sent')
world.send(:create,0,:infantry,2)
assert_equal(:visible,seat.survey(2)[:visibility])
press.call(39)
assert_equal(2,field.cursor_sector,'Plain arrows crossed a known blocked passage')
press.call(17,39)
assert_equal(3,field.cursor_sector,'Ctrl+Right must bypass the passage without moving troops')
assert_equal(2,n.call)
press.call(18,77)
assert_equal(1,form.index,'Alt+M should leave the map')
chat.set_text('draft') 
press.call(9)
assert_equal(2,form.index)
press.call(18,77)
assert_equal(0,form.index,'Alt+M from any table field should return directly to the map')
press.call(122)
assert_equal(0,form.index,'F11 is an information key, not a focus change')
assert_equal('Alice, Bob',said.last)
press.call(18,77)
assert_equal(2,form.index,'Alt+M must remember the previous table field')
press.call(18,77)
press.call(118)
assert_equal(1,form.index,'F7 should focus the chat')
assert_equal('draft',chat.text)
form.index=0
press.call(35)
assert(said.last.include?('90%'),'End must not change global volume')
press.call(36)
assert(said.last.include?('100%'),'Home must restore the battlefield volume')
press.call(17,32)
press.call(39)
assert_equal('Northeast',said.last)
press.call(27)
assert_equal(0,called)
press.call(27)
assert_equal(1,called,'Escape must still reach the native leave button when nothing is selected for cancellation')

press.call(69)
press.call(17,89) # no riders: a later order must not go to the previous worker
assert_equal([],view.selection)
press.call(69)
press.call(57) # empty saved group 9
assert_equal([],view.selection)

# A pressed Alt combination must disarm ELTEN's standalone Alt menu on
# release, including when used to repeat an order in a native form.
probe=0
cancel=grid.method(:cancel_pending_alt_menu)
grid.define_singleton_method(:cancel_pending_alt_menu) { probe+=1;cancel.call }
press.call(18,82)
assert_equal(1,probe)
form_trap=0
form.on(:key_s){form_trap+=1}
press.call(17,83)
assert_equal(0,form_trap,'Global S handled the map selection a second time')

# Independent inventory of every distinct binding in the pinned original.
# Grid combinations must exist with the precise modifiers, including aliases.
reference=File.readlines(File.expand_path('../../fixtures/power_empires_player_bindings.txt',__dir__),chomp:true).reject { |l| l.empty? || l.start_with?('#') }
assert_equal(164,reference.size)
keys={'RETURN'=>13,'KP_ENTER'=>13,'BACKSPACE'=>8,'TAB'=>9,'ESCAPE'=>27,'SPACE'=>32,'QUOTE'=>222,
  'BACKSLASH'=>220,'SEMICOLON'=>186,'PAGEUP'=>33,'PAGEDOWN'=>34,'HOME'=>36,'END'=>35,'KP_PLUS'=>107,'KP_MINUS'=>109}
sources=grid.instance_variable_get(:@by_key)
reference.each do |line|
  route,binding=line.split('|')
  next unless route=='grid'
  parts=binding.split
  button=parts.pop
  vk=keys[button] || (/\AF(\d+)\z/.match(button) ? 111+button[1..].to_i : button.ord)
  mods=parts.map { |v| {'CTRL'=>:control,'ALT'=>:option,'SHIFT'=>:shift}.fetch(v) }.sort
  if %w[F1 F2].include?(button) && (mods.empty? || mods==[:shift])
    # PG owns F1 help and F2 volume; Shift+F1 belongs to Elten. The native
    # help/host regression checks their actual shared dispatcher paths.
    assert(sources.fetch(vk,[]).none? { |src,_| Array(src)[1..].sort==mods },"Original #{binding} still captures help/volume")
    next
  end
  if button=='F3' && mods.empty?
    assert(sources.fetch(vk,[]).none? { |src,_| Array(src)[1..].empty? },'F3 still captures PG volume')
    mods=[:option]
  end
  if mods.empty? && %w[F5 F6].include?(button)
    # Explicit local adaptation: these original alert keys now keep Elten's
    # volume action; the history uses Ctrl+- / Ctrl+= instead.
    assert(sources.fetch(vk,[]).empty?,"Original #{button} still captures volume")
    vk={'F5'=>189,'F6'=>187}.fetch(button)
    mods=[:control]
  end
  assert(sources.fetch(vk,[]).any? { |src,_| Array(src)[1..].sort==mods },"Missing original binding: #{binding}")
end
# Vehicle keys must distinguish individual selection, the entire family
# and expansion of a single type, even in a mixed fleet.
sea=pe::Terrain.new(4,2,types:[:plain]*4+[:sea]*4,passages:[[0,1],[1,2],[2,3]])
world=pe::World.new(map:sea,starts:[0,3],deposits:{})
ships=[:boat,:destroyer,:destroyer,:battleship,:submarine,:air_transport,:gunship].map do |k|
  world.send(:lent_unit,0,k,4)
end
far=world.send(:lent_unit,0,:destroyer,5)
world.send(:lent_unit,1,:destroyer,4)
seat=pe::Seat.new(world,0)
field=pe::Playfield.new(seat,announce:->(s){said<<s},objective:->{''},choose:->(*){nil},confirm:->(*){true})
view=field.instance_variable_get(:@view)
view.goto(4)
field.grid.jump_to(0,1)
driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
form=GameRoomUI::Form.new([field.grid,EditBox.new('Chat')],program:Object.new,quiet:true)
form.extend(pe::MapTabRouting)
form.instance_variable_set(:@wait,true)
driver.root=form
selected=-> { view.selection.map(&:first).sort }
local=ships.map(&:id).sort
all=local+[far.id]
destroyers=ships.select { |u| u.kind==:destroyer }.map(&:id)
hold=->(*keys) do
  driver.keys=[keys,keys,keys,[]]
  2.times { driver.tick(form);form.update }
  first=selected.call
  driver.tick(form)
  raw="\0"*256
  keys.each { |code| raw.setbyte(code,0x80) }
  EltenAPI::KeyboardState.update(raw_state:raw,events:[[keys.last,:repeat]],now:driver.frames*0.1)
  assert(EltenAPI::KeyboardState.current.repeated[keys.last],'Auto-repeat event not delivered')
  form.update
  driver.tick(form);form.update
  assert_equal(first,selected.call,'Holding a key changed selection')
end
press.call(186)
assert_equal(local,selected.call)
press.call(17,80)
assert_equal(all,selected.call)
10.times do
  press.call(80)
  break if view.selection.first[1]==:destroyer
end
assert_equal([:destroyer],view.selection.map { |r| r[1] })
press.call(49)
assert_equal(destroyers,selected.call)
press.call(17,49)
assert_equal(destroyers+[far.id],selected.call)
view.directory_select([destroyers.last])
hold.call(18,80)
assert_equal(destroyers,selected.call,'Expand one destroyer to its local group')
assert(said.last.include?('2 units: destroyers'),said.last)
press.call(18,16,80)
assert_equal(destroyers+[far.id],selected.call,'Changing scope skipped the selected type')
assert(said.last.include?('3 units: destroyers'),said.last)
press.call(18,16,80)
assert_equal([:battleship],view.selection.map { |r| r[1] })
press.call(186)
order=[:gunship,:air_transport,:boat,:destroyer,:battleship,:submarine]
(order+order.take(1)).each do |kind|
  press.call(18,80)
  assert_equal(ships.select { |u| u.kind==kind }.map(&:id),selected.call)
  assert_equal(4,view.sector)
end
press.call(17,18,80)
assert_equal([:gunship],view.selection.map { |r| r[1] },'Ctrl+Alt+P triggered vehicle selection')
press.call(18,77)
assert_equal(1,form.index)
press.call(18,80)
assert_equal([:gunship],view.selection.map { |r| r[1] },'Map shortcut intercepted chat')
press.call(18,77)
view.goto(5)
press.call(18,80)
assert_equal([far.id],selected.call)
press.call(18,80)
assert_equal([far.id],selected.call)
view.goto(6)
press.call(18,80)
assert_equal([],selected.call)
assert_equal('No matching units.',said.last)
# Native repeat selection is timed by physical key presses, not game ticks.
driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
driver.root=form
time=1000
field.define_singleton_method(:selection_clock_ms) { time }
view.goto(4)
press.call(186)
assert_equal(local,selected.call)
press.call(186)
assert_equal([:gunship],view.selection.map { |r| r[1] })
press.call(17,186)
assert_equal(all,selected.call)
4.times { press.call(17,186) }
assert_equal(destroyers+[far.id],selected.call)
2.times { press.call(17,80);assert_equal(all,selected.call) }
view.goto(0)
field.grid.jump_to(0,0)
dragons=[0,3,1,2,3].map do |age|
  dragon=world.send(:lent_unit,0,:dragon,0)
  dragon.dragon_stage=age
  dragon
end
remote_dragon=world.send(:lent_unit,0,:dragon,1)
remote_dragon.dragon_stage=2
world.send(:lent_unit,1,:dragon,0).dragon_stage=3
ages=-> { view.selection.map { |r| view.dragon_stage(r.first) }.sort }
hold.call(75)
assert_equal([0,1,2,3,3],ages.call)
[[3,3],[2],[1],[0],[0,1,2,3,3],[3,3]].each do |expected|
  time+=700
  press.call(75)
  assert_equal(expected,ages.call)
end
time+=701
press.call(75)
assert_equal([0,1,2,3,3],ages.call)
# Keep Ctrl down between consecutive taps. Only K is released.
driver.keys=[[17,75],[17],[17,75],[17],[17,75],[]]
[[0,1,2,2,3,3],[3,3],[2,2]].each do |expected|
  2.times { driver.tick(form);form.update }
  assert_equal(expected,ages.call)
end
press.call(75)
assert_equal([0,1,2,3,3],ages.call)
press.call(86)
press.call(75)
assert_equal([0,1,2,3,3],ages.call,'An unrelated command should end the tap sequence')
view.goto(1)
press.call(75)
assert_equal([remote_dragon.id],selected.call)
view.goto(0)
dragons.select { |dragon| dragon.dragon_stage==3 }.each { |dragon| world.send(:kill,dragon) }
press.call(75)
assert_equal([0,1,2],ages.call)
press.call(75)
assert_equal([2],ages.call,'No legendary dragons remain, so the first subgroup should be great dragons')
press.call(18,77)
press.call(18,77)
press.call(75)
assert_equal([0,1,2],ages.call,'Returning from chat must reset the tap sequence')
{70=>%i[infantry stone_golem],71=>%i[archer skeleton],76=>%i[mage priest necromancer]}.each do |vk,kinds|
  troops=kinds.reverse.map { |kind| world.send(:lent_unit,0,kind,0) }
  other=world.send(:lent_unit,0,kinds.first,1)
  [[],[17]].each do |mod|
    press.call(*mod,vk)
    assert_equal((troops.map(&:id)+(mod.empty? ? [] : [other.id])).sort,selected.call)
    kinds.each do |kind|
      press.call(*mod,vk)
      assert_equal([kind],view.selection.map { |r| r[1] }.uniq)
    end
  end
end
assert_equal(0,n.call,'Selection must not submit orders')
puts "Checked #{reference.size} original keyboard combinations against native routes and the explicit host/developer exceptions."
puts 'Native map and table: useful targets, queued/priority orders, shortcuts, terrain, immersion, chat, players, cancellation and focus passed.'

