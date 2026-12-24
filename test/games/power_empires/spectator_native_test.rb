# encoding: UTF-8
# frozen_string_literal: true
require_relative '../../support/duck_challenge_native'
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/spectator_field'
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../../lib/power_empires/remote_seat'
include GameRoomTest::Assertions

class PerspectiveMenuDriver < DuckChallengeNativeDriver
  attr_accessor :root,:answer
  attr_reader :dialogs
  def initialize; super;@dialogs=[];end
  def tick(form)
    if form.is_a?(Form) && !form.equal?(root) && form.instance_variable_get(:@wait) && !@dialogs.include?(form)
      @dialogs<<form
      key,index=answer
      form.fields.first.index=index unless index.nil?
      snapshot(tap(key),[])
    else
      snapshot([],[])
    end
  end
end
r=GameRoomPowerEmpires
host=r::HostedMatch.new(match_id:'native-observer',layout: :crossroads,seed:10,accounts:%w[Alice Bob],owner:'Alice',spectators:true)
now=0.0
seat=r::RemoteSeat.new(r::LocalObservation.new(host,'Coach'),clock:->{now})
pump=-> { 16.times { seat.refresh;now+=0.1 } }
pump.call
said=[]
field=r::SpectatorField.new(seat,announce:->(s){said<<s},objective:->{''},
  choose:->(title,labels){GameRoomUI.choose_index(title,labels)},confirm:->(*) {raise 'Observer confirmation'},
  skirmish:true,participant_name:->(i){%w[Alice Bob][i]})
driver=PerspectiveMenuDriver.new
chat=EditBox.new('Chat',text:'Coaching draft',quiet:true)
form=GameRoomUI::Form.new([field.grid,chat],quiet:true)
form.extend(r::MapTabRouting)
driver.root=form
field.grid.focus
assert_equal(1,said.size,'Observer opening was interrupted by a second utterance')
assert(said.first.include?('Alt+F11'),'Opening has no perspective shortcut')
field.grid.focus
assert_equal(1,said.size,'Refocus repeated introduction')
# Ordinary navigation crosses closed passages; it never commands a unit.
before=host.world.roster(0)
driver.frame(form,driver.tap(39))
assert_equal(1,field.cursor_sector)
pump.call
field.remote_frame
%w[A M E S W].each { |key| driver.frame(form,driver.tap(key.ord)) }
driver.frame(form,driver.tap(121,modifiers:[18]))
assert_equal([],driver.dialogs,'Observer received commands or a surrender menu')
assert_equal(before,host.world.roster(0))
assert_equal(0,host.world.summary(0)[:sequence])

driver.answer=[27,nil]
SpeechOutput.reset
driver.frame(form,driver.tap(122,modifiers:[18]))
assert_equal(nil,seat.spectator_perspective)
assert_equal(0,form.index)
assert_equal(1,SpeechOutput.calls.count { |s,*| s.include?('Observer perspective') })
assert_equal('Coaching draft',chat.text)
driver.answer=[13,2]
driver.frame(form,driver.tap(122,modifiers:[18]))
assert_equal(1,seat.spectator_perspective)
assert_equal('Perspective: Bob',said.last)
successor=r::RemoteSeat.new(r::LocalObservation.new(host,'Coach'),clock:->{now})
16.times { successor.refresh;now+=0.1 }
restored=r::SpectatorField.new(successor,announce:->(s){said<<s},objective:->{''},
  choose:->(*){nil},confirm:->(*){false},skirmish:true)
restored.resume_navigation(field.navigation)
assert_equal(1,successor.spectator_perspective,'Changing the host reset the observer to the full map')
successor.send(:reconnect)
16.times { successor.refresh; now+=0.1 }
assert_equal(1,successor.spectator_perspective,'Reconnecting reset the observer to the full map')
assert_equal(0,form.index)
assert(!EltenAPI::KeyboardState.current.pressed[13],'Perspective confirmation leaked Enter')
pump.call
field.remote_frame
enemy_sector=host.world.roster(0).first[2]
field.instance_variable_get(:@view).goto(enemy_sector)
field.send(:refresh_cell)
pump.call
assert_equal(host.world.survey(1,enemy_sector)[:visibility],seat.survey(enemy_sector)[:visibility])
driver.answer=[13,0]
driver.frame(form,driver.tap(122,modifiers:[18]))
pump.call
assert_equal(:visible,seat.survey(enemy_sector)[:visibility])
field.remote_frame
field.dispatch(:inspect)
assert(said.last.include?('Alice'),'Full map did not identify unit owners')
assert_equal(1,said.last.scan('Timber').length,said.last)
assert(!said.last.include?('..'),said.last)
field.dispatch(:next_object)
assert(said.last.include?('Alice'),'Object browsing lost the owner')
field.dispatch(:examine)
assert_equal(0,host.world.summary(0)[:sequence],'Enter issued an order while observing')

{'en'=>'Observer perspective','pl'=>'Perspektywa obserwatora','cs'=>'Pohled diváka',
 'es'=>'Perspectiva del espectador','ru'=>'Перспектива наблюдателя'}.each do |language,heading|
  GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>language})
  SpeechOutput.reset
  driver.frame(form,driver.tap(122,modifiers:[18]))
  assert_equal(1,SpeechOutput.calls.count { |s,*| s.include?(heading) },"Perspective heading in #{language}")
end
driver.frame(form,driver.tap(118))
assert_equal(1,form.index,'F7 did not focus chat')
count=driver.dialogs.size
driver.frame(form,driver.tap(122,modifiers:[18]))
assert_equal(count,driver.dialogs.size,'Observer shortcut ran inside chat')

GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>'en'})
[[{},false],[{1=>:easy},true]].each do |bots,allowed|
  training=r::HostedMatch.new(match_id:'practice-native',layout: :crossroads,seed:10,
    accounts:['Alice','bot:Bob'],owner:'Alice',bots:bots,spectators:true)
  own=training.seat(0)
  active=r::Playfield.new(own,announce:->(s){said<<s},objective:->{''},
    choose:->(title,labels){GameRoomUI.choose_index(title,labels)},confirm:->(*){true},skirmish:true)
  driver=PerspectiveMenuDriver.new
  active_form=GameRoomUI::Form.new([active.grid,EditBox.new('Chat',quiet:true)],quiet:true)
  active_form.extend(r::MapTabRouting)
  driver.root=active_form
  driver.answer=[13,1]
  driver.frame(active_form,driver.tap(122,modifiers:[18]))
  assert_equal(allowed,own.practice_view?,'Active full map did not respect human/AI roster')
  assert_equal(allowed ? 1 : 0,driver.dialogs.size)
  assert_equal(0,own.summary[:sequence],'Practice view submitted a game order')
  if allowed
    far=training.world.roster(1).first[2]
    assert_equal(:visible,own.survey(far)[:visibility])
    driver.frame(active_form,driver.tap(69))
    assert(!active.instance_variable_get(:@view).selection.empty?,'Full-map mode lost control of own workers')
    driver.answer=[13,0]
    driver.frame(active_form,driver.tap(122,modifiers:[18]))
    assert_equal(false,own.practice_view?)
    assert_equal(training.world.survey(0,far),own.survey(far))
  end
end
puts 'Observer native controls: one opening, read-only keys, navigation, full/player/cancel, owners, focus/chat and five languages passed.'
