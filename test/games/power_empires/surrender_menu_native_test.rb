# frozen_string_literal: true
require_relative '../../support/duck_challenge_native'
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/hosted_match'
include GameRoomTest::Assertions

class SurrenderMenuDriver < DuckChallengeNativeDriver
  attr_accessor :root, :answers, :before_confirm
  attr_reader :dialogs
  def initialize
    super
    @dialogs=[]
  end
  def tick(form)
    if form.is_a?(Form) && !form.equal?(root) && form.instance_variable_get(:@wait) && !@dialogs.include?(form)
      @dialogs<<form
      key,index=answers.shift || raise('Unexpected ending dialog')
      list=form.fields.first
      list.index=index unless index.nil?
      before_confirm&.call if @dialogs.size==2
      snapshot(tap(key),[])
    else
      snapshot([],[])
    end
  end
end

# Use a non-host seat of the real authority. Closing the ending picker must
# not close the table, and withdrawing one army must not stop other sides.
make=->(answers,skirmish=true) do
  match=GameRoomPowerEmpires::HostedMatch.new(match_id:'surrender-native',layout:'m1',seed:903045156,
    accounts:%w[Host Guest Third],owner:'Host')
  seat=match.seat(1)
  driver=SurrenderMenuDriver.new
  driver.answers=answers
  said=[]
  field=GameRoomPowerEmpires::Playfield.new(seat,announce:->(s){said<<s},objective:->{''},
    choose:->(title,labels){GameRoomUI.choose_index(title,labels)},
    confirm:->(title){GameRoomUI.choose_index(title,%w[No Yes])==1},skirmish:skirmish)
  chat=EditBox.new('Chat',text:'Keep my draft.',quiet:true)
  leave=Button.new('Leave')
  left=[]
  leave.on(:press){left<<true}
  form=GameRoomUI::Form.new([field.grid,chat,leave],quiet:true)
  form.extend(GameRoomPowerEmpires::MapTabRouting)
  form.cancel_button=leave
  driver.root=form
  SpeechOutput.reset
  [match,seat,field,driver,form,chat,left,said]
end

# Escape, continuing, and declining confirmation leave every army untouched.
[[[27,nil]],[[13,0]],[[13,1],[27,nil]],[[13,1],[13,0]]].each do |answers|
  match,seat,field,driver,form,chat,left=make.call(answers)
  before=match.world.roster(1)
  driver.frame(form,driver.tap(121,modifiers:[18]))
  assert_equal(before,match.world.roster(1))
  assert_equal(0,seat.summary[:sequence])
  assert_equal(0,form.index)
  assert_equal([],left,'Ending picker closed the table')
  assert_equal('Keep my draft.',chat.text)
  assert_equal(1,SpeechOutput.calls.count { |s,*| s.include?('End battle') },'Ending prompt was missing or duplicated')
  assert(!EltenAPI::KeyboardState.current.pressed[13] && !EltenAPI::KeyboardState.current.pressed[27],'Closing key leaked')
  driver.frame(form,driver.tap(118))
  assert_equal(1,form.index,'F7 no longer opens chat')
  count=driver.dialogs.size
  driver.frame(form,driver.tap(121,modifiers:[18]))
  assert_equal(count,driver.dialogs.size,'Map ending shortcut ran inside chat')
end

match,seat,field,driver,form,chat,left,said=make.call([[13,1],[13,1]])
others=[match.world.roster(0),match.world.roster(2)]
driver.frame(form,driver.tap(121,modifiers:[18]))
assert_equal([],match.world.roster(1),'Guest did not surrender')
assert_equal(1,seat.summary[:sequence],'Confirmation submitted surrender more than once')
assert_equal(others,[match.world.roster(0),match.world.roster(2)],'Surrender removed another army')
match.step
assert_equal(nil,match.world.outcome,'Guest ended the entire three-player battle')
assert_equal([],left,'Surrender left the table')
assert_equal(0,form.index,'Surrender did not return to the battle map')
enemy=match.world.roster(2).first
assert(!match.world.visible?(1,enemy[2]),'Surrendered guest still sees the remaining battle')
assert_equal(:remembered,match.world.survey(1,enemy[2])[:visibility],'Surrendered guest lost the map geography')
assert_equal(:finished,seat.order(:move,[enemy[0]],enemy[2]),'Surrendered guest controls another army')
driver.frame(form,driver.tap(121,modifiers:[18]))
assert_equal('You are already observing this battle.',said.last)
assert_equal(2,driver.dialogs.size,'Already surrendered player got another confirmation')

# The battle can end while the confirmation is open. Do not send a stale order.
match,seat,field,driver,form=make.call([[13,1],[13,1]])
driver.before_confirm=-> {match.seat(1).order(:resign,[]);match.step}
driver.frame(form,driver.tap(121,modifiers:[18]))
assert_equal(1,seat.summary[:sequence],'A stale confirmation submitted another order')

match,seat,field,driver,form=make.call([],false)
driver.frame(form,driver.tap(121,modifiers:[18]))
assert_equal([],driver.dialogs,'Skirmish ending leaked into campaign controls')

match,seat,field,driver,form=make.call(Array.new(5) { [13,0] })
{'en'=>'End battle','pl'=>'Zakończenie partii','cs'=>'Ukončení bitvy',
 'es'=>'Finalizar la batalla','ru'=>'Завершение битвы'}.each do |language,heading|
  GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>language})
  SpeechOutput.reset
  driver.frame(form,driver.tap(121,modifiers:[18]))
  assert_equal(1,SpeechOutput.calls.count { |s,*| s.include?(heading) },"Wrong or repeated heading in #{language}")
  assert_equal(0,seat.summary[:sequence],'Language change caused surrender')
end
puts 'Surrender menu: native keyboard, cancel/confirm, guest authority, retained table/chat, observation and stale confirmation passed.'
