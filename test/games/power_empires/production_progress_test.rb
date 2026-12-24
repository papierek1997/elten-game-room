# frozen_string_literal: true
require 'json'
require_relative '../../../lib/power_empires/match'
require_relative '../../../lib/power_empires/soundscape'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

land=GameRoomPowerEmpires::Terrain.new(12,1,types:[:plain]*12,passages:(0...11).map { |n| [n,n+1] })
w=GameRoomPowerEmpires::World.new(map:land,starts:[0,3,11],deposits:{},gold:240,wood:240,garrisons:[{worker:1},{worker:1},{worker:1}])
# A nearby opponent has vision of the factory but does not own it. A third seat
# sees neither it nor its progress. Place no troops with automatic jobs here.
w.send(:create,1,:farm,1)
farm=w.send(:create,0,:farm,0)
mill=w.send(:create,0,:mill,0)
w.send(:create,0,:barracks,0)
hall=w.roster(0).find { |r| r[1]==:hall }.first
seq=0; order=->(op,id,k=nil){ w.command(0,seq+=1,op,[id],k) }
c=GameRoomPowerEmpires::Cues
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
  train_once:[hall,:worker,GameRoomPowerEmpires::Training::UNITS[:worker][3]],
  research:[mill.id,:shafts,GameRoomPowerEmpires::Development::TECH[:shafts][3]],
  upgrade:[hall,:keep,GameRoomPowerEmpires::TechTree.price_and_time(:keep)[1]]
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
wait=GameRoomPowerEmpires::Training::UNITS[:worker][3]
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
ledger=GameRoomPowerEmpires::Production.new(gold:40,wood:0,capacity:0)
starts=[];ledger.on_job { |id,t,duration| starts<<[id,t,duration] }
ledger.add(1,:hall,rally:0);ledger.order(1,:worker)
60.times { ledger.advance };assert_equal([],starts)
ledger.change_capacity(1);assert_equal([[1,60,GameRoomPowerEmpires::Training::UNITS[:worker][3]]],starts)

played=[];bank=Object.new;bank.define_singleton_method(:play){|id,pan,volume,**opts| played<<[id,pan,volume,opts[:semitones]];true}
mix=GameRoomPowerEmpires::Soundscape.new(bank,12)
mix.render([[0,c::COUNT_KEYS[:own][3],GameRoomPowerEmpires::Terrain.point(30,0)]],tick:1,listener:0)
assert_equal([6103],played.map(&:first));assert(played.first[1]>0)
assert_equal(-2,played.first.last)
mix.render([[0,c::COUNT_KEYS[:other][6],GameRoomPowerEmpires::Terrain::CENTER]],tick:2,listener:8)
mix.render([[0,c::COUNT_KEYS[:other][6],GameRoomPowerEmpires::Terrain::CENTER]],tick:3,listener:0,audible:false)
assert_equal(1,played.size)

# One factory, four perspectives. The ally has shared vision. Only the
# near enemy can see the producer; the far enemy hears no progress at all.
teams=GameRoomPowerEmpires::World.new(map:land,starts:[0,5,3,11],teams:[0,0,1,2],deposits:{},
  gold:240,wood:240,garrisons:Array.new(4) { {worker:1} })
teams.send(:create,2,:farm,1)
teams.send(:create,0,:farm,0)
building=teams.roster(0).find { |r| r[1]==:hall }.first
assert_equal(:ok,teams.command(0,1,:train_once,[building],:worker))
counts=Array.new(4) { [] }
(wait+1).times do
  4.times do |listener|
    teams.take_activity(listener).each do |_,cue,_|
      counts[listener]<<cue if c::COUNT_RECORDINGS.key?(cue)
    end
  end
  teams.step
end
assert_equal([c::COUNT_KEYS[:own],c::COUNT_KEYS[:ally],c::COUNT_KEYS[:other],[]],counts)
# Locale selection and relative pitch are independent. Polish falls back
# to the default spoken clips. No progress playback requests effect 1327.
{'pl'=>0,'en'=>0,'cs'=>10000,'es'=>20000,'ru'=>30000}.each do |lang,offset|
  field=GameRoomPowerEmpires::Soundscape.new(bank,12,language:lang)
  [[:own,6100,-2],[:ally,6100,-4],[:other,6000,-1]].each_with_index do |(side,base,shift),i|
    played.clear
    c::COUNT_KEYS.fetch(side).each_with_index do |key,n|
      field.render([[0,key,GameRoomPowerEmpires::Terrain::CENTER]],tick:11*i+n,listener:0)
    end
    assert_equal((0..10).map { |n| [base+offset+n,shift] },played.map { |r| [r.first,r.last] })
  end
end

# Exercise the real voice pool. A previous shift must not accumulate on
# reuse, nor may an ally bend the pitch of a sound already playing.
voice=Struct.new(:basefrequency,:frequency,:volume,:pan,:position,:busy,:closed) do
  def playing?; !!busy; end
  def play; self.busy=true; end
  def close; self.closed=true; end
end
opened=[]
host=Object.new
host.define_singleton_method(:create_sound_from_asset) do |id|
  h=voice.new(48000,48000)
  opened<<[id,h]
  h
end
saved=[]
rec=Object.new
rec.define_singleton_method(:field) { |op,data| saved << data.merge('op'=>op) }
pool=GameRoomPowerEmpires::Bank.new(host,ids:[6103,6003])
pool.recorder=rec
assert(!pool.warm(1))
assert_equal(1,opened.size)
assert(pool.warm(2))
assert_equal(3,opened.size)
field=GameRoomPowerEmpires::Soundscape.new(pool,12,language:'pl')
events=[:own,:ally,:other].map { |side| [0,c::COUNT_KEYS[side][3],GameRoomPowerEmpires::Terrain::CENTER] }
assert_equal(3,field.render(events,tick:0,listener:0).size)
assert_equal([[-4,6103],[-2,6103],[-1,6003]],saved.map { |d| [d['semitones'],d['id']] }.sort)
assert_equal([38098,42763,45306],opened.map { |_,h| h.frequency.round }.sort)
assert_equal(1,saved.map { |r| r['gain'] }.uniq.size,'Recording must keep the original spatial gain')
opened.each do |name,h|
  db=20*Math.log10(h.volume/saved.first['gain'])
  assert((db-(name==c.name(6103) ? 3.0 : 0.0)).abs<0.001,'Only the shared three needs a 3 dB lift')
end
assert_equal([6103],c::COUNT_GAIN.keys)
assert(opened.count { |name,_| name==c.name(6103) }==2)
assert(opened.all? { |_,h| h.playing? })
assert_equal(3,opened.size)
opened.each { |_,h| h.busy=false }
[-2,-4,-4,-2].each do |steps|
  assert(pool.play(6103,0,1,semitones:steps))
  h=opened.first.last
  assert((h.frequency-48000*2**(steps/12.0)).abs<0.001)
  assert_equal(1.0,h.volume,'Full level must not clip after the correction')
  h.busy=false
end
assert(pool.play(6103,0,1))
assert_equal(48000,opened.first.last.frequency)
assert(!saved.last.key?('semitones'))
pool.close
assert(opened.all? { |_,h| h.closed })
puts(ARGV.include?('--json') ? JSON.generate(traces) : 'Training, research and upgrade: 0 to 10, position, ownership, fog, housing, cancel, stop and destruction passed.')
