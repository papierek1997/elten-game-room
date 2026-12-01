# frozen_string_literal: true
require_relative '../support/recordings'
include RecordingTest
R = GameRoomRecordings

# Delay the real writer until explicitly drained. No device or timing threshold:
# count which side encodes, in what order, and check the exported bytes instead.
class HeldRecordingWriter
  attr_reader :result
  def start(&job); return false if @job || @result; @job=job; true; end
  def finish
    job,@job=@job,nil
    @result=[job.call,nil]
  rescue StandardError=>error
    @result=[nil,error]
  end
  def take; result,@result=@result,nil; result; end
  def close; @job=@result=nil; end
end

Dir.mktmpdir('pg-contact-recording-') do |dir|
  program=RecordingTest::Program.new(dir)
  writer=HeldRecordingWriter.new
  now=0.0
  trace=[]
  input=context
  meta=R::Document.metadata(game:'axel_pong',game_name:'Axel Pong',players:input.fetch('players'))
  capture=R::Capture.new(program:program,metadata:meta,clock:->{now},context:->{trace << :capture; input},work:writer)
  renderer=Object.new
  renderer.define_singleton_method(:feedback){|*,**|trace << :feedback; :sounded}
  renderer.define_singleton_method(:update){|*,**|trace << :update; :mixed}
  client=Struct.new(:recording).new(capture)
  tap=R::AudioTap.new(renderer,client)
  snapshot=scene
  generated=0
  json_trace=TracePoint.new(:call,:c_call){|tp|generated+=1 if tp.self.equal?(JSON) && tp.method_id==:generate}
  json_trace.enable do
    assert(tap.feedback(snapshot,viewer:0,paused:false)==:sounded)
    now+=0.1
    assert(tap.update(snapshot,viewer:0,paused:false)==:mixed)
    assert(trace==[:feedback,:capture,:update,:capture],'Live audio waited for the passive recorder')
    (R::Capture::BATCH-2).times { now+=0.1; capture.frame(snapshot,paused:false) }
  end
  assert(generated.zero?, 'The collision/UI frame serialized a recording')
  snapshot.fetch('p')[0]=19
  input.fetch('scores')[0]=1
  before=capture.snapshot
  json_trace.enable { writer.finish }
  assert(generated==R::Capture::BATCH,'Each detached row must be encoded exactly once by the writer')
  capture.pump
  after=capture.snapshot
  [before,after].each do |lease|
    rows=lease.document.fetch('timeline')
    assert(rows.size==R::Capture::BATCH && rows.all?{|row| row.dig('data','snapshot','p',0)==25.0 && row.dig('data','scores',0).zero?},
      'An in-flight or written export lost the original contact state')
  end
  capture.close

  # A too-large last partial batch must not bypass either cap when exported
  # before the worker gets a turn. A full batch refuses it at the writer.
  [1,R::Capture::BATCH].each do |size|
    meta=R::Document.metadata(game:'axel_pong',game_name:'Axel Pong',players:%w[Alice Bob])
    w=HeldRecordingWriter.new
    c=R::Capture.new(program:program,metadata:meta,clock:->{0.0},context:->{input},work:w)
    c.audio('announce',['x'*R::Capture::ROW_LIMIT],{})
    (size-1).times{c.frame(scene,paused:false,force:true)}
    if size==1
      refuses(R::Invalid){c.snapshot.document}
    else
      w.finish; c.pump
      assert(c.error.is_a?(R::Invalid),'Writer ignored the row bound')
      refuses(R::Unavailable){c.snapshot.document}
    end
    c.close
  end
  assert(R::Capture.account_row!(R::Capture::BYTE_LIMIT-3,1)==R::Capture::BYTE_LIMIT)
  refuses(R::Unavailable){R::Capture.account_row!(R::Capture::BYTE_LIMIT-2,1)}
end
puts 'PASS contact audio precedes passive capture; one off-thread encoding, both export boundaries, exact byte limits'
