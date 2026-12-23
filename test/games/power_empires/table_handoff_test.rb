# frozen_string_literal: true
require_relative '../../../lib/power_empires/table_handoff'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

class HandoffTestPipe
  attr_reader :epoch,:inbox,:targets
  attr_accessor :drop
  def initialize(bus,name)
    @bus,@name,@epoch,@inbox,@targets=bus,name,'realistic-epoch',[],[]
    bus[name]=self
  end
  def connected?; true; end
  def enable_events(*,**);end
  def tick;end
  def close;@closed=true;end
  def take_events;@inbox.shift(@inbox.length);end
  def send_event(bytes,only:)
    raise 'closed' if @closed
    @targets << only
    packet=GameRoomRealtime::Protocol.decode(bytes,match:'migration',epoch:@epoch)
    raise 'invalid wire packet' unless packet
    if @drop
      @drop=false
    else
      @bus.fetch(only).inbox<<[@name,packet]
    end
    true
  end
end

cfg={match_id:'ordinary-table',accounts:%w[Alice Bob],layout: :crossroads,seed:10}
clock=0.0
bus={}
old_pipe=HandoffTestPipe.new(bus,'Alice')
new_pipe=HandoffTestPipe.new(bus,'Ref')
src=GameRoomPowerEmpires::HostedMatch.new(**cfg,owner:'Alice')
35.times do |i|
  src.seat(0).order(:rally,[1],i)
  src.step
end
common={key:'migration',previous:'Alice',owner:'Ref',clock:->{clock},config:cfg}
old=GameRoomPowerEmpires::TableHandoff.new(**common,viewer:'Alice',source:src,channel:old_pipe)
new_ref=GameRoomPowerEmpires::TableHandoff.new(**common,viewer:'Ref',source:nil,channel:new_pipe)
assert_equal(:holding,src.mode)
assert_equal(:paused,src.seat(0).order(:train,[1],:worker))
old_pipe.drop=true
new_pipe.inbox<<['Not the old referee',{'d'=>{'part'=>{}}}]
old_pipe.inbox<<['Not Ref',{'d'=>{'received'=>'x'}}]
old.committed('NOT Ref','a'*32)
assert_equal(:holding,src.mode)
200.times do
  new_ref.frame;old.frame;clock+=0.1
  break if new_ref.digest
end
assert(!new_ref.failed && new_ref.digest)
assert_equal(['Alice'],new_pipe.targets.uniq)
assert_equal(['Ref'],old_pipe.targets.uniq)
assert_equal(src.world.summary(0),new_ref.authority.world.summary(0))
assert_equal(src.world.roster(1),new_ref.authority.world.roster(1))
old.committed('NOT Ref',new_ref.digest[0,32])
assert(old.acknowledged)
old.committed('Ref',new_ref.digest[0,32])
assert_equal(:retired,src.mode)
assert_equal(:ok,new_ref.authority.seat(1).order(:train,[5],:worker))
old.close;new_ref.close
lonely=GameRoomPowerEmpires::TableHandoff.new(**common,viewer:'Ref',source:nil,channel:HandoffTestPipe.new(bus,'Ref'))
clock+=46
lonely.frame
assert(lonely.failed && !lonely.authority && !lonely.digest)
lonely.close

# If the last receipt is lost, the previous owner can be inside the leave
# dialogue, unable to observe the public stack until that dialogue closes.
bus={}
sender=HandoffTestPipe.new(bus,'Alice')
receiver=HandoffTestPipe.new(bus,'Ref')
source=GameRoomPowerEmpires::HostedMatch.new(**cfg,owner:'Alice')
source.step
old=GameRoomPowerEmpires::TableHandoff.new(**common,viewer:'Alice',source:source,channel:sender)
successor=GameRoomPowerEmpires::TableHandoff.new(**common,viewer:'Ref',source:nil,channel:receiver)
successor.frame
old.frame
clock+=46 # A full reply already waiting in the inbox wins over the timeout.
successor.frame
receiver.drop=true
successor.frame
old.frame
assert(successor.digest && !old.acknowledged)
clock+=1
successor.frame
old.frame
assert(old.acknowledged,'Lost handoff receipt left the previous owner waiting for timeout')
assert_equal(:holding,source.mode,'A private acknowledgement alone must not retire the old battle')
sent=receiver.targets.size
10.times { successor.frame }
assert_equal(sent,receiver.targets.size,'Repeats must respect the retry interval')
clock+=46
successor.frame
assert_equal(sent,receiver.targets.size,'Receipts must not repeat forever')
old.close
successor.close
puts 'Ordinary handoff: authenticated directed chunks, retry after loss, observer as referee, unchanged armies, old clock retired and honest timeout.'
