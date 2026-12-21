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
puts "Checked #{reference.size} original keyboard combinations against native routes and the explicit host/developer exceptions."
puts 'Native map and table: useful targets, queued/priority orders, shortcuts, terrain, immersion, chat, players, cancellation and focus passed.'

