# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/recordings'
require_relative '../../../lib/recordings/ui'
require_relative '../../../lib/power_empires/recording_player'

# The separate battlefield player owns its own progress timer. Drive it via
# the real library dispatch, changing only the clock and the account provider.
doc=GameRoomRecordings::Document
meta=doc.metadata(game:'power_empires',game_name:'Power Empires',players:['Test'],seat:0)
meta['duration_ms']=3000
value=doc.header(meta).merge('timeline'=>[
  {'t'=>0,'kind'=>'field','data'=>{'op'=>'start'}},
  {'t'=>300,'kind'=>'field','data'=>{'op'=>'voice','text'=>'Isolated report'}},
  {'t'=>3000,'kind'=>'field','data'=>{'op'=>'end'}}])
program=Object.new
account='Alice'
library=GameRoomRecordings::Library.new(program,account:account,current_account:-> {account})
program.define_singleton_method(:recording_library) {library}
$native_tutorial_driver=BackgroundHelpNativeDriver.new
GameRoomLocalization.boot(host_language:'en',settings:{'interface_language'=>'en'})
original=GameRoomUI::Form.instance_method(:wait)
begin
  [['aLIce',false],['Bob',false],['Bob',true]].each do |next_account,covered|
    account='Alice'
    player=progress=nil
    now=0.0
    trace=TracePoint.new(:call) do |t|
      player=t.self if t.defined_class==GameRoomPowerEmpires::RecordingPlayer && t.method_id==:show
      progress=t.self if t.defined_class==GameRoomRealtime::Progress && t.method_id==:attach
    end
    GameRoomUI::Form.define_method(:wait) do
      raise 'Missing battlefield player or native timer' unless player&.playing && progress
      player.instance_variable_set(:@clock,-> {now})
      player.tick
      now=1.0; account=next_account; SpeechOutput.reset
      progress.update(background:covered)
      spoken=SpeechOutput.calls.map(&:first)
      if next_account=='Bob'
        raise 'Stale battlefield timer survived' if player.playing || progress.timer.starttime
        fields.first.press
        raise 'Stale player restarted or spoke' if player.playing || spoken.include?('Isolated report')
      else
        raise 'Valid battlefield replay lost speech' unless player.playing && spoken.include?('Isolated report')
      end
    end
    trace.enable { GameRoomRecordings::UI.new(program).play(value) }
  end
ensure
  GameRoomUI::Form.define_method(:wait,original)
end
# Both old recordings and new pitched numbers go through the actual player.
voice_rows=[[26103,nil],[26103,-2],[26103,-4],[6006,-1],[6004,nil],[1327,nil],[1321,nil]]
events=voice_rows.each_with_index.map do |(id,steps),i|
  d={'op'=>'sound','id'=>id,'pan'=>0.5,'xy'=>nil,'gain'=>1}
  d['semitones']=steps if steps
  {'kind'=>'field','t'=>50*(i+1),'data'=>d}
end
[1050,1064,1307,1308,1321,6115,6119,6120,6121,6122].each_with_index do |id,i|
  events << {'kind'=>'field','t'=>400+i,'data'=>{'op'=>'ambient','key'=>i+1,'id'=>id,'xy'=>[0,0],'gain'=>1,'loop'=>false,'start'=>true}}
end
tape=value.merge('timeline'=>[value['timeline'].first,*events,value['timeline'].last])
doc.validate(tape)
buildings=[]
hear=[]
sink=Object.new
sink.define_singleton_method(:ambient) { |_,id,*_,**kw| buildings<<id; true }
sink.define_singleton_method(:warm) { |_| true }
sink.define_singleton_method(:play) { |id,_,_,**kw| hear<<[id,kw[:semitones]]; true }
clock=0.0
reader=GameRoomPowerEmpires::RecordingPlayer.new(Object.new,tape,bank:sink,clock:-> { clock },voice:->(_) {})
reader.toggle; reader.tick; clock=0.5; reader.tick
raise 'Replay changed the actor or pitch' unless hear==[[26103,-2],[26103,-2],[26103,-4],[6006,-1],[6004,-1],[6121,nil]]
raise 'Replay did not use current buildings' unless buildings==[6122,6116,6117,6118,6121,6115,6119,6120,6121,6122]
# A late load can be followed by a newer position in the same frame.
# Once the new position plays, do not replay the older position afterwards.
positions=[]
sink.define_singleton_method(:ambient) { |_,_,x,*_,**kw| positions<<x; positions.size>1 }
ambient_rows=[1,2].map do |x|
  {'kind'=>'field','t'=>100,'data'=>{'op'=>'ambient','key'=>1,'id'=>6115,'xy'=>[x,0],'gain'=>1,'loop'=>false,'start'=>true}}
end
moving=value.merge('timeline'=>[value['timeline'].first,*ambient_rows,value['timeline'].last])
doc.validate(moving)
clock=0.0
reader=GameRoomPowerEmpires::RecordingPlayer.new(Object.new,moving,bank:sink,clock:-> { clock },voice:->(_) {})
reader.toggle; reader.tick; clock=0.2; reader.tick; reader.tick
raise 'Replayed an obsolete position after successful audio' unless positions==[1,2]
# A burst may share the final timestamp. Resuming mid-burst must not
# rewind to the beginning or silently skip the rest of the batch.
dense=75.times.map { |i| {'kind'=>'field','t'=>3000,'data'=>{'op'=>'voice','text'=>"End #{i}"}} }
tail=value.merge('timeline'=>[value['timeline'].first,*dense,value['timeline'].last])
doc.validate(tail)
sink.define_singleton_method(:silence) {}
sink.define_singleton_method(:keep_ambient) { |_| }
spoken=[]
clock=0.0
reader=GameRoomPowerEmpires::RecordingPlayer.new(Object.new,tail,bank:sink,clock:-> { clock },voice:->(s) { spoken<<s })
reader.toggle; reader.tick; clock=3.0; reader.tick
raise 'Test did not reach a capped final batch' unless reader.playing && spoken.size==63
reader.toggle; reader.toggle; reader.tick
raise 'Resuming a dense final batch restarted the replay' unless !reader.playing && spoken==dense.map { |r| r['data']['text'] }
puts 'PASS Power Empires library playback respects case, revoked visits and covered timers'
