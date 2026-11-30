# frozen_string_literal: true
require 'json'
require_relative '../../../lib/sound_rts/match'
require_relative '../../../lib/sound_rts/soundscape'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

land=GameRoomRTS::Terrain.new(12,1,types:[:plain]*12,passages:(0...11).map { |n| [n,n+1] })
w=GameRoomRTS::World.new(map:land,starts:[0,3,11],deposits:{},gold:240,wood:240,garrisons:[{worker:1},{worker:1},{worker:1}])
# A nearby opponent has vision of the factory but does not own it. A third seat
# sees neither it nor its progress. Place no troops with automatic jobs here.
w.send(:create,1,:farm,1)
farm=w.send(:create,0,:farm,0)
mill=w.send(:create,0,:mill,0)
w.send(:create,0,:barracks,0)
hall=w.roster(0).find { |r| r[1]==:hall }.first
seq=0; order=->(op,id,k=nil){ w.command(0,seq+=1,op,[id],k) }
c=GameRoomRTS::Cues
numbers=->(seat){w.take_activity(seat).filter_map { |s,k,p| id=c::COUNT_RECORDINGS[k]; [id,p] if id }}
traces={}
# Aborted non-training work must not announce further percentages. Use the
# same orders as the field and then immediately reuse the same building.
[[:research,mill.id,:shafts],[:upgrade,hall,:keep]].each do |op,id,target|
  assert_equal(:ok,order.call(op,id,target))
  assert_equal([6100],numbers.call(0).map(&:first))
  assert_equal(:ok,order.call(:cancel_job,id))
  8.times { w.step;assert_equal([],numbers.call(0)) }
  numbers.call(1)
end
{
  train_once:[hall,:worker,GameRoomRTS::Training::UNITS[:worker][3]],
  research:[mill.id,:shafts,GameRoomRTS::Development::TECH[:shafts][3]],
  upgrade:[hall,:keep,GameRoomRTS::TechTree.price_and_time(:keep)[1]]
}.each do |op,(unit,kind,max)|
  assert_equal(:ok,order.call(op,unit,kind),op.to_s)
  ours=[]; theirs=[]; far=[]
  (0..max+2).each do |t|
    ours.concat(numbers.call(0)); theirs.concat(numbers.call(1)); far.concat(numbers.call(2))
    w.step
  end
  assert_equal((6100..6110).to_a,ours.map(&:first),op.to_s)
  assert_equal((6000..6010).to_a,theirs.map(&:first),op.to_s)
  assert_equal([],far,op.to_s)
  assert_equal([w.owned_point(0,unit)],ours.map(&:last).uniq)
  traces[op]=ours.map { |id,_| id-6100 }
end
assert(w.instance_variable_get(:@progress_times).empty?)
# Hold two ordinary orders at the same building. Both keep their actual
# completion ticks. The native mixer must never get a 10 and the next 0 in
# the same frame (irrespective of how it sorts equal-priority sounds).
wait=GameRoomRTS::Training::UNITS[:worker][3]
twice=[]
2.times { assert_equal(:ok,order.call(:train_once,hall,:worker)) }
(0..2*wait).each do |tick|
  twice.concat(numbers.call(0).map { |id,_| [tick,id] })
  w.step
end
assert_equal((6100..6110).to_a*2,twice.map(&:last))
assert_equal([wait,2*wait],twice.filter_map { |t,id| t if id==6110 })
assert(twice[11][0]>twice[10][0])
assert_equal(:ok,order.call(:train_once,hall,:worker))
numbers.call(0);w.step
assert_equal(:ok,order.call(:cancel_training,hall,nil))
50.times { w.step; assert_equal([],numbers.call(0)) }
assert_equal(:ok,order.call(:train,hall,:worker))
assert_equal(:ok,order.call(:stop_training,hall,nil))
heard=numbers.call(0);50.times { w.step;heard.concat(numbers.call(0)) }
assert_equal((6100..6110).to_a,heard.map(&:first))
assert_equal(:ok,order.call(:train_once,hall,:worker))
numbers.call(0);w.send(:kill,w.instance_variable_get(:@entities).fetch(hall))
50.times { w.step;assert_equal([],numbers.call(0)) }
assert(w.instance_variable_get(:@progress_jobs).empty?)

# A producer which cannot reserve housing is genuinely idle. Production
# resumes at zero once, not at a clock-based synthetic percentage.
ledger=GameRoomRTS::Production.new(gold:40,wood:0,capacity:0)
starts=[];ledger.on_job { |id,t,duration| starts<<[id,t,duration] }
ledger.add(1,:hall,rally:0);ledger.order(1,:worker)
60.times { ledger.advance };assert_equal([],starts)
ledger.change_capacity(1);assert_equal([[1,60,GameRoomRTS::Training::UNITS[:worker][3]]],starts)

played=[];bank=Object.new;bank.define_singleton_method(:play){|id,pan,volume,**opts| played<<[id,pan,volume];true}
mix=GameRoomRTS::Soundscape.new(bank,12)
mix.render([[0,c::COUNT_KEYS.last[3],GameRoomRTS::Terrain.point(30,0)]],tick:1,listener:0)
assert_equal([1327,6103],played.map(&:first));assert(played.all? { |_,p,_| p>0 })
mix.render([[0,c::COUNT_KEYS.first[6],GameRoomRTS::Terrain::CENTER]],tick:2,listener:8)
mix.render([[0,c::COUNT_KEYS.first[6],GameRoomRTS::Terrain::CENTER]],tick:3,listener:0,audible:false)
assert_equal(2,played.size)
puts(ARGV.include?('--json') ? JSON.generate(traces) : 'Training, research and upgrade: 0 to 10, position, ownership, fog, housing, cancel, stop and destruction passed.')
