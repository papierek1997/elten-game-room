# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/recordings'
require_relative '../../../lib/recordings/ui'
require_relative '../../../lib/sound_rts/recording_player'

# The separate battlefield player owns its own progress timer. Drive it via
# the real library dispatch, changing only the clock and the account provider.
doc=GameRoomRecordings::Document
meta=doc.metadata(game:'sound_rts',game_name:'SoundRTS',players:['Test'],seat:0)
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
      player=t.self if t.defined_class==GameRoomRTS::RecordingPlayer && t.method_id==:show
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
puts 'PASS SoundRTS library playback respects case, revoked visits and covered timers'
