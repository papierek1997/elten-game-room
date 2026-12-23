# frozen_string_literal: true
require_relative '../../../lib/power_empires/journey'
require_relative '../../../lib/power_empires/recording_format'
require_relative '../../../lib/recordings/prepared'
require_relative '../../../lib/recordings/capture'
require_relative '../../../lib/power_empires/field_recording'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
store=Class.new do
  def initialize; @files={}; end
  def read_json(file,default:); GameRoomRecordings::Document.copy(@files.fetch(file,default)); end
  def update_json(file,default:); h=read_json(file,default:default); yield h; @files[file]=GameRoomRecordings::Document.copy(h); end
end.new
journey=GameRoomPowerEmpires::Journey.new(store,'Player')
m=journey.start(0,seed:181)
s=m.journal.controller; worker=s.roster.find { |r| r[1]==:worker }.first
assert_equal(:ok,s.order(:work,[worker],[s.roster.first[2],0]))
300.times { m.step }
assert_equal(:workers,s.order(:repair_all,[s.roster.find { |r| r[1]==:hall }.first]))
reference=->(story){ [story.world.tick,story.world.summary(0),story.journal.controller.roster,story.journal.controller.owned_point(worker)] }
expected=reference.call(m)
assert(journey.save_mission)
assert(GameRoomPowerEmpires::Journey.new(store,'SomeoneElse').checkpoint(0).nil?)
assert_equal(:abandoned,journey.leave(m))
next_journey=GameRoomPowerEmpires::Journey.new(store,'PLAYER'); save=next_journey.checkpoint(0)
replay=next_journey.start(0,snapshot:save)
# A heavy restore gets a slice per UI update; both commands and ticks
# count. Stop after the first command even if the 32-step cap is far away.
assert(!replay.journal.advance { true })
assert_equal(0,replay.world.tick,'The restoration ignored its per-frame time limit')
assert_equal(1,replay.world.summary(0)[:sequence])
assert(!replay.journal.advance(budget:3)); assert(replay.journal.loading?)
200.times { break if replay.journal.advance(budget:7) }
assert_equal(expected,reference.call(replay))
80.times { m.step; replay.step }
assert_equal(reference.call(m),reference.call(replay),'Restoring a mid-mission order must preserve its future, not just its displayed state')
# The frontier tutorial has no defeat trigger. Test a real defeat in the
# stand-alone outpost instead, preserving that mission's own saved slot.
assert_equal(:abandoned,next_journey.leave(replay))
outpost=next_journey.start(:outpost,seed:181); outpost.step
assert(next_journey.save_mission); before_loss=next_journey.checkpoint(:outpost)
outpost.world.remove_side(0); outpost.step
assert_equal(:defeat,next_journey.leave(outpost))
assert_equal(before_loss,next_journey.checkpoint(:outpost),'Losing a mission must not erase the manual save')
bad=GameRoomRecordings::Document.copy(save); bad['orders'].first[2]='not-what-happened'
fresh=GameRoomPowerEmpires::Campaign.open(0,seed:181)
fresh.journal.load(bad)
assert_raises(GameRoomPowerEmpires::MissionJournal::Invalid) { fresh.journal.advance }
doc=GameRoomRecordings::Document
recorder=Object.new
recorder.define_singleton_method(:create_game_recording) do |_game,players:,options:,viewer:,complete_start:,clock:,context:|
  meta=doc.metadata(game:'power_empires',game_name:'Power Empires',players:players,seat:0,options:options,complete_start:complete_start)
  capture=GameRoomRecordings::Capture.new(program:self,metadata:meta,clock:clock,context:context,work:Object.new)
  raise 'A battlefield without its opening must not be exportable' unless capture.awaiting_first_frame?
  capture
end
started_capture=GameRoomPowerEmpires::FieldRecording.start(recorder,Object.new,['Player'],'Player',true,-> { 1.0 })
assert(!started_capture.awaiting_first_frame?, 'A Power Empires battlefield starts with an event, never a ball frame')
assert_equal('start', started_capture.snapshot.document.fetch('timeline').first.dig('data','op'))
meta=doc.metadata(game:'power_empires',game_name:'Power Empires',players:['Player'],seat:0);meta.merge!('duration_ms'=>9000,'complete_end'=>true)
row=->(time,op,payload={}) { {'kind'=>'field','t'=>time,'data'=>payload.merge('op'=>op)} }
ambient={'key'=>1,'id'=>GameRoomPowerEmpires::Cues::ALL_IDS.first,'xy'=>[0.2,-0.4],'loop'=>true,'gain'=>0.6,'start'=>true}
shot={'id'=>26103,'pan'=>0.5,'xy'=>nil,'gain'=>1}
rows=[row.call(0,'start'),row.call(120,'ambient',ambient),row.call(200,'sound',shot),row.call(450,'sound',shot)]+520.times.map { |i| row.call(1000+i*10,'voice',{'text'=>"Line #{i}"}) }+
  [row.call(7100,'drop',{'key'=>1}),row.call(9000,'end')]
prepared=GameRoomRecordings::Prepared.load(JSON.generate(doc.header(meta).merge('timeline'=>rows)))
assert_equal(1,prepared.field_states.fetch(512).size)
assert_equal([26103],prepared.field_sound_ids)
assert_equal('end',prepared['timeline'].last.dig('data','op'))
bad_rows=rows.dup; bad_rows.insert(1,row.call(0,'start'))
assert_raises(GameRoomRecordings::Invalid) { doc.validate(doc.header(meta).merge('timeline'=>bad_rows)) }
assert_raises(GameRoomRecordings::Invalid) { doc.validate(doc.header(meta).merge('timeline'=>rows[0...-1])) }
# Old recordings lack pitch metadata. New ones may include a shift only
# on the matching original number, including localized actors.
voices=[shot,shot.merge('semitones'=>-2),shot.merge('semitones'=>-4),
        shot.merge('id'=>6006,'semitones'=>-1)]
sounds=[row.call(0,'start')]+voices.each_with_index.map { |d,i| row.call(50*(i+1),'sound',d) }+[row.call(9000,'end')]
tape=GameRoomRecordings::Prepared.load(JSON.generate(doc.header(meta).merge('timeline'=>sounds)))
assert_equal(voices.map { |d| d['semitones'] },tape['timeline'][1,4].map { |r| r.dig('data','semitones') })
[[-2,1327],[-4,6006],[-1,26103],[1,6103],[-99,6103],[nil,6103],['-2',6103],[-2.0,6103]].each do |pitch,id|
  forged=[row.call(0,'start'),row.call(10,'sound',shot.merge('id'=>id,'semitones'=>pitch)),row.call(9000,'end')]
  assert_raises(GameRoomRecordings::Invalid) { doc.validate(doc.header(meta).merge('timeline'=>forged)) }
end
puts 'Campaign checkpoint, separate accounts, invalid replay, deterministic continuation, and seekable battlefield audio verified.'

