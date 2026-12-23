# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/campaign_screen'
require_relative '../../../lib/power_empires/client'
require_relative '../../../lib/game_surfaces/specifications'
include GameRoomTest::Assertions

r=GameRoomPowerEmpires
module Session
  def self.name; 'SpeechTest'; end
  def self.token; 'campaign-test'; end
end
program=Object.new
program.define_singleton_method(:read_json) { |_path,default:| default }
program.define_singleton_method(:update_json) { |*| raise 'Speech test must not save' }
screen=r::CampaignScreen.new(program,account:'SpeechTest')
client=r::Client.new(program,nil)
fixtures={
  campaign: -> {
    story=r::Campaign.open(0)
    field=r::Playfield.new(story.journal.controller,announce:screen.instance_variable_get(:@say),
      announce_automatically:screen.instance_variable_get(:@say_automatically),
      objective:story.method(:goal),introduction:false,choose:->(*){},confirm:->(*){})
    [story,field]
  },
  table: -> {
    story=r::Campaign.open(0)
    [story,client.send(:make_field,story.journal.controller,nil)]
  }
}
assert_equal(EltenAPI::Speech,method(:speak).owner,'Test must call native speak, not model UI stub')
fixtures.each do |route,make|
  _story,field=make.call
  SpeechOutput.reset
  field.dispatch(:objective)
  field.receive_notices([[0,:attack,0,:ranged,1,true]],tick:0)
  field.receive_notices([[4,:under_attack,1,:melee,1]],tick:4)
  field.receive_notices([[16,:researched,0,:shafts,1]],tick:16)
  field.receive_notices([[28,:built,0,:farm,1]],tick:28)
  field.receive_notices([[29,:surrender,0,1,1],[29,:eliminated,1,2,1]],tick:29)
  field.finish_notices
  assert_equal([true,false,false,false,false,false,false],SpeechOutput.calls.map(&:last),"#{route}: automatic speech interrupted")
  assert_equal(7,SpeechOutput.queue.size,"#{route}: text lost before synthesizer finished")
  field.dispatch(:objective)
  assert_equal(1,SpeechOutput.queue.size,"#{route}: manual read did not clear pending speech")
  assert_equal(true,SpeechOutput.calls.last[2])
  field.send(:browse_event_history,-1)
  assert(SpeechOutput.calls.last[0].include?('defeated'),"#{route}: interrupted event disappeared from history")

  _story,field=make.call
  SpeechOutput.reset
  field.receive_notices([[0,:attack,0,:ranged,1,true],[0,:surrender,0,1,1]],tick:0,audible:false)
  field.finish_notices(audible:false)
  field.receive_notices([],tick:1)
  assert_equal([],SpeechOutput.calls,"#{route}: covered notices replayed")

  # Deferred remote order replies are automatic, immediate order feedback is
  # deliberate. Two delayed receipts must not cancel each other or a V read.
  SpeechOutput.reset
  field.dispatch(:objective)
  field.send(:speak_order_result,:full,0,nil,nil,automatic:true)
  field.send(:speak_order_result,:full,0,nil,nil,automatic:true)
  assert_equal([true,false,false],SpeechOutput.calls.map(&:last))
end

# The real local battle stops ticking immediately at completion. Pending
# outcomes must be flushed BEFORE the finished callback, just once.
[false,true].each do |background|
  story,field=fixtures[:campaign].call
  now=0.0
  finish_calls=0
  battle=r::Battle.new(story.world,clock:->{now},advance:-> {
    story.world.instance_variable_set(:@outcome,0)
    story.world.define_singleton_method(:take_events) { |_| [[0,:surrender,0,1,1],[0,:eliminated,0,2,1]] }
  },finished:->(_) {
    finish_calls+=1
    assert_equal(background ? 0 : 2,SpeechOutput.calls.size,'Finished callback preceded participant outcomes')
  })
  battle.listen(0,field:field)
  SpeechOutput.reset
  battle.frame(background:background)
  now=0.25
  battle.frame(background:background)
  battle.frame(background:background)
  assert_equal(1,finish_calls)
  battle.close
  battle.frame
  assert_equal(1,finish_calls,'Closed battle produced speech work')
end

# Terminal table surface: attach silently, announce once on active update,
# later Tab/focus is manual and can cancel the native queue. No timer/thread.
client.instance_variable_set(:@end_status,:finished)
client.instance_variable_set(:@result_text,'Victory')
client.instance_variable_set(:@report,'Statistics')
spec=GameSurfaces::BattleMapSpec.new
client.bind_surface_spec(spec)
summary=spec.control
SpeechOutput.reset
speak('Last participant outcome',stop:false,break_sequence:false)
summary.focus(nil,nil,false)
assert_equal(1,SpeechOutput.calls.size,'Silent attachment spoke')
driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
form=GameRoomUI::Form.new([summary,Button.new('Close')],program:program,quiet:true)
driver.root=form
form.instance_variable_set(:@wait,true)
driver.keys=[[],[]]
2.times { driver.tick(form);form.update }
assert_equal(2,SpeechOutput.calls.size,'Result repeated on idle update')
assert_equal([false,false],SpeechOutput.calls.map(&:last),'Result interrupted final notice')
assert_equal('Last participant outcome',SpeechOutput.queue.first)
assert(summary.text.include?('Victory') && summary.text.include?('Statistics'),'Result lost its content')
summary.focus
assert_equal(true,SpeechOutput.calls.last[2],'Explicit refocus must interrupt')
assert_equal(1,SpeechOutput.queue.size)
assert(client.presents_game_result?(nil),'Common presenter would duplicate final result')
client.close
client.progress_frame

# Results are also queued when the active table is on chat rather than the
# map. Covered progress remains silent; returning does not repeat the result.
now=0.0
chat_client=r::Client.new(program,nil,clock:->{now})
chat_client.start
chat_client.instance_variable_set(:@end_status,:finished)
chat_client.instance_variable_set(:@result_text,'Finished while chatting')
chat_spec=GameSurfaces::BattleMapSpec.new
chat_client.bind_surface_spec(chat_spec)
SpeechOutput.reset
chat_client.progress_frame(background:true)
assert_equal([],SpeechOutput.calls)
now=1.0
chat_client.progress_frame(background:false)
assert_equal(1,SpeechOutput.calls.size)
assert_equal(false,SpeechOutput.calls.last[2])
now=2.0
chat_client.progress_frame(background:false)
assert_equal(1,SpeechOutput.calls.size,'Idle chat replayed the result')
chat_client.close
now=3.0
chat_client.progress_frame(background:false)
assert_equal(1,SpeechOutput.calls.size,'Closed client retained a speech callback')
puts 'Automatic speech: native mission/table FIFO, manual cancellation/history, background, delayed replies, final drain and persistent result passed.'
