# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/campaign_screen'
include GameRoomTest::Assertions

module Session
  def self.name; 'BriefingTest'; end
  def self.token; 'campaign-result'; end
end

class CampaignResultDriver
  attr_reader :form
  def initialize(steps)
    @steps,@previous,@frames=steps,[],0
    $native_tutorial_driver=self
    EltenAPI::KeyboardState.reset
  end
  def tick(form)
    @frames+=1
    raise 'Campaign result did not close' if @frames>80
    keys=[]
    if form.is_a?(GameRoomUI::Form) && form.instance_variable_get(:@wait)
      @form ||=form
      assert(@form.equal?(form),'Result unexpectedly opened another form')
      step=@steps.shift
      raise 'Result exhausted its finite input sequence' unless step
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

%w[en pl cs es ru].each do |language|
  GameRoomLocalization.boot(directory:File.expand_path('../../../locale',__dir__),settings:{'interface_language'=>language})
  story=GameRoomPowerEmpires::Campaign.open(0)
  story.world.instance_variable_set(:@outcome,0)
  program=Object.new
  saved=[]
  program.define_singleton_method(:save_audio_history) { |screen| saved<<screen }
  program.define_singleton_method(:read_json) { |_path,default:| default }
  screen=GameRoomPowerEmpires::CampaignScreen.new(program,account:Session.name)
  screen.instance_variable_set(:@say,->(*) { raise 'A separate announcement would be cut by result focus' })
  screen.instance_variable_set(:@say_automatically,->(line) { speak(line,stop:false,break_sequence:false) })
  screen.instance_variable_set(:@choose,->(*) { raise 'Result must not be a transient choice list' })
  records=[]
  recording=Object.new
  recording.define_singleton_method(:field) { |*args| records<<args }
  screen.instance_variable_set(:@recording,recording)
  expected=story.victory_text
  SpeechOutput.reset
  speak('Last battle notice',stop:false,break_sequence:false)
  first_result_focus=true
  check=->(form) do
    assert_equal(0,form.index)
    assert_equal(3,form.fields.size)
    summary=form.fields.first
    assert(summary.is_a?(GameRoomUI::HelpText),'Result uses a native readable text field')
    assert((summary.flags & EditBox::Flags::ReadOnly)!=0,'Result cannot be edited')
    assert((summary.flags & EditBox::Flags::MultiLine)!=0,'Result has multiline navigation')
    assert(summary.text.include?(expected),'Victory text disappeared from the result')
    assert(summary.text.include?(GameRoomPowerEmpires::Results.text(story.world.summary(0)[:score])),'Statistics disappeared')
    assert(SpeechOutput.calls.any? { |call| call.first.include?(expected) },'First focus did not read the result')
    if first_result_focus
      assert_equal('Last battle notice',SpeechOutput.queue.first,'Result focus cut off the battle notice')
      assert_equal(false,SpeechOutput.calls.last[2],'Automatic result interrupted speech')
      first_result_focus=false
    end
  end
  driver=CampaignResultDriver.new([check,[9],[],[9],[],[13],[],
    ->(form){assert_equal([screen],saved);assert(form.instance_variable_get(:@wait),'Save closed the result');assert(form.fields.first.text.include?(expected),'Save removed the result')},
    [16,9],[],[16,9],[],check,[27],[]])
  screen.send(:present_result,story,:victory,0)
  assert_equal(%w[voice end],records.map(&:first),'Final recording must contain result and score once, then end')
  assert(records.first.last.fetch('text').include?(expected),'Recording omitted the result')
  assert(!driver.form.instance_variable_get(:@wait),'Escape did not close the result')

  # With recording disabled, the persistent result still exists; Enter from
  # the multiline readout closes rather than silently editing a newline.
  screen.instance_variable_set(:@recording,nil)
  [:defeat,:unsaved_victory].each do |result|
    SpeechOutput.reset
    d=CampaignResultDriver.new([->(form){assert_equal(2,form.fields.size);assert_equal(0,form.index);assert(!form.fields.first.text.empty?,'No text without recording')},[13],[]])
    screen.send(:present_result,story,result,0)
    assert(!d.form.instance_variable_get(:@wait),'Enter did not close the result')
  end

  # The first briefing states the construction objective before its story.
  intro=[]
  mission=GameRoomPowerEmpires::Campaign.open(0)
  field=GameRoomPowerEmpires::Playfield.new(mission.journal.controller,announce:->(s){intro<<s},
    choose:->(*){},confirm:->(*){},objective:mission.method(:goal),opening:mission.opening)
  field.introduce
  assert_equal(1,intro.size)
  assert(intro.first.start_with?(mission.goal),'Long narrative preceded the concrete objective')
  assert(intro.first.include?(mission.opening),'Introduction omitted the story')
  field.introduce
  assert_equal(1,intro.size,'Introduction repeated')

  [0,3,5,8,9,10].each do |chapter|
    mission=GameRoomPowerEmpires::Campaign.open(chapter)
    SpeechOutput.reset
    check_briefing=->(form) do
      assert_equal(0,mission.world.tick,'Mission advanced during briefing')
      assert_equal(0,form.index)
      assert_equal(3,form.fields.size)
      text=form.fields.first
      assert(text.is_a?(GameRoomUI::HelpText),'Briefing is not native readable text')
      assert_equal(mission.briefing,text.text.gsub("\r\n","\n"))
      assert(text.text.start_with?(mission.goal),'Goal must precede guidance')
      assert(SpeechOutput.calls.any? { |call| call.first.include?(mission.goal) },'Briefing was not announced')
    end
    idle=Array.new(25) { ->(_form){assert_equal(0,mission.world.tick,'Reading time advanced simulation')} }
    driver=CampaignResultDriver.new([check_briefing,*idle,[9],[],[16,9],[],check_briefing,[13],[]])
    assert(screen.send(:present_briefing,mission,chapter),'Enter did not accept briefing')
    assert(!driver.form.instance_variable_get(:@wait),'Briefing stayed open after Start')
    CampaignResultDriver.new([check_briefing,[27],[]])
    assert(!screen.send(:present_briefing,mission,chapter),'Escape started mission')

    duplicate=[]
    field=GameRoomPowerEmpires::Playfield.new(mission.journal.controller,announce:->(s){duplicate<<s},
      choose:->(*){},confirm:->(*){},objective:mission.method(:goal),introduction:false)
    field.introduce
    assert_equal([],duplicate,'Acknowledged briefing repeated over live combat')

    # Read the actual mission goal through the native map binding, without
    # opening the briefing again or changing focus, selection or orders.
    form=GameRoomUI::Form.new([field.grid,Button.new('Leave')],program:program,quiet:true)
    form.extend(GameRoomPowerEmpires::MapTabRouting)
    form.instance_variable_set(:@wait,true)
    driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
    driver.root=form
    driver.keys=[[120],[]] # F9 down and release.
    view=field.instance_variable_get(:@view)
    before=[view.sector,view.selection,mission.world.summary(0)[:sequence]]
    duplicate.clear
    2.times { driver.tick(form);form.update }
    assert_equal([mission.goal],duplicate,'F9 must read the mission goal exactly once')
    assert_equal(0,form.index,'Reading the goal moved focus away from the map')
    assert_equal(before,[view.sector,view.selection,mission.world.summary(0)[:sequence]],'Reading the goal changed the game')
    form.instance_variable_set(:@wait,false)
  end

  # Exercise the real run/ensure path: cancellation must leave the Journey
  # reusable, without constructing simulation progress or opening audio.
  storage=Object.new
  storage.define_singleton_method(:read_json) { |_path,default:| default }
  storage.define_singleton_method(:update_json) { |*| raise 'Cancelled briefing wrote campaign state' }
  journey=GameRoomPowerEmpires::Journey.new(storage,'BriefingTest')
  screen.instance_variable_set(:@journey,journey)
  CampaignResultDriver.new([->(_){assert_equal(0,journey.mission.world.tick)},[27],[]])
  assert_equal(:abandoned,screen.run(0))
  assert_equal(nil,journey.mission,'Escape left a running mission')
  assert_equal(:abandoned,journey.leave(journey.start(0)),'Cancelled mission could not be restarted')
end

# Resume a saved mission. Returning to the map and a failed save must both
# keep the same form open until the player explicitly leaves without saving.
GameRoomLocalization.boot(directory: File.expand_path('../../../locale', __dir__), settings: {'interface_language'=>'en'})
pe = GameRoomPowerEmpires
checkpoint = pe::Campaign.open(0).journal.snapshot
program = Object.new
program.define_singleton_method(:read_json) do |path, default:|
  path == pe::Journey::SLOTS ? {Session.name.downcase => {'0' => checkpoint}} : default
end
program.define_singleton_method(:update_json) { |*| raise IOError, 'Cannot save' }
program.define_singleton_method(:create_sound_from_asset) { |*| nil }
choices = [0, 0, 1, 2] # Resume, return to mission, save and leave, leave without saving.
choose = lambda do |_title, _options, default|
  assert_equal(0, default)
  choices.shift
end
spoken = []
screen = pe::CampaignScreen.new(program, account: Session.name, say: ->(line) { spoken << line }, choose: choose)
still_playing = ->(form) { assert_equal(0, form.index, 'Lost map focus after declining to leave') }
CampaignResultDriver.new([[], [27], [], still_playing, [27], [], still_playing, [27], []])
assert_equal(:abandoned, screen.run(0))
assert_equal([], choices)
assert_equal(1, spoken.count('The mission could not be saved.'))

puts 'Campaign briefing and results: native text, focus, Tab/back, frozen pregame, Enter/Escape, cancellation cleanup, no duplicate introduction, saving and outcomes passed in five languages.'
