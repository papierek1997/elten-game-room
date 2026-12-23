require_relative '../../../lib/power_empires/audio_link'
require_relative '../../../lib/power_empires/match'
require_relative '../../../lib/power_empires/soundscape'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
k=GameRoomPowerEmpires::AudioLink
channel=Class.new do
  attr_reader :sent
  attr_accessor :fail
  def initialize; @sent=[];end
  def send(bytes,only:);return false if fail;@sent<<[only,JSON.parse(bytes)];true;end
end.new
map=GameRoomPowerEmpires::Terrain.new(7,1,types:[:plain]*7,passages:(0...6).map { |s| [s,s+1] })
w=GameRoomPowerEmpires::World.new(map:map,starts:[0,6],deposits:{0=>[100,0],6=>[0,100]})
authority=GameRoomPowerEmpires::Match.new(w,%w[A B])
now=0.0
host=k.new(channel,'battle',->{now})
guest=k.new(channel,'battle',->{now})
bank=Object.new
bank.define_singleton_method(:play) { |*| true }
mix=GameRoomPowerEmpires::Soundscape.new(bank,7)
host.subscribe('B','guest',authority)
host.subscribe('Spectator','public',authority)
assert_equal(:ok,w.command(0,1,:work,[2],[0,0]))
assert_equal(:ok,w.command(1,1,:work,[6],[6,1]))
w.step
host.broadcast(authority,'e')
assert_equal(1,channel.sent.size)
name,frame=channel.sent.first
assert_equal('B',name)
assert_equal([[6,k::CODE[:harvest_wood]]],frame['d']['fx'].map { |r| r.take(2) }.uniq,'Only sounds from B’s visible timber site may be sent to B')
assert_equal(frame['d']['fx'].size,frame['d']['fx'].uniq.size,'Workers in separate positions may sound, but do not duplicate one source')
assert(frame['d']['fx'].first.fetch(2).between?(0,10200))
host.broadcast(authority,'e')
assert_equal(1,channel.sent.size)
guest.receive(frame,'wrong-client')
assert_equal([],guest.present(mix,listener:6))
guest.receive(frame,'guest')
heard=guest.present(mix,listener:5)
assert_equal(:harvest_wood,heard.first[2])
assert_equal([],guest.present(mix,listener:5))
guest.receive(frame,'guest')
assert_equal([],guest.present(mix,listener:5))
poor=JSON.parse(JSON.generate(frame))
poor['n']=3;poor['d']['tick']=2;poor['d']['fx']=[[-1,0]]
guest.receive(poor,'guest')
assert_equal([],guest.present(mix,listener:5))
now+=2
poor['d']['fx']=frame['d']['fx']
guest.receive(poor,'guest')
assert_equal([],guest.present(mix,listener:5),'A covered game must not replay queued sounds')
channel.fail=true
8.times { w.step;host.broadcast(authority,'e') }
channel.fail=false
80.times { w.step;host.broadcast(authority,'e') }
assert(channel.sent.size>1,'A dropped audio packet permanently silenced the guest')
assert(channel.sent.all? { |n,p| n=='B' && p['d']['fx'].all? { |s,_| s==6 } })
assert_equal(48,k::LIMIT)
max=GameRoomRealtime::Protocol.encode(match:'m'*96,epoch:'e'*16,sequence:345601,kind:'state',
  body:{'tick'=>345600,'client'=>'a'*16,'fx'=>[[4095,k::EVENTS.size-1,10200]]*48})
assert(max.bytesize<=GameRoomRealtime::Protocol::MAX_BYTES)
# Keep the original and allied wire tokens in place when adding carrier flight.
cues=GameRoomPowerEmpires::Cues
old=(cues::EVENTS.keys+[:production]-cues::COUNT_KEYS[:ally]-[:transport_flight,:offensive_signal]).sort
assert_equal(old+cues::COUNT_KEYS[:ally]+[:transport_flight,:offensive_signal],k::EVENTS)
team=GameRoomPowerEmpires::World.new(map:map,starts:[0,3,6],teams:[0,0,1],deposits:{},gold:50,wood:20,
  garrisons:Array.new(3) { {worker:1} })
team.send(:create,0,:farm,0)
side=GameRoomPowerEmpires::Match.new(team,%w[A B C])
hall=team.roster(0).find { |r| r[1]==:hall }.first
channel.sent.clear
host.reset;guest.reset
host.subscribe('B','guest',side)
assert_equal(:ok,team.command(0,1,:train_once,[hall],:worker))
team.step
host.broadcast(side,'e')
assert_equal('B',channel.sent.first.first)
guest.receive(channel.sent.first.last,'guest')
actual=[]
remote=Object.new
remote.define_singleton_method(:play) { |id,pan,gain,**options| actual<<[id,options[:semitones]]; true }
guest.present(GameRoomPowerEmpires::Soundscape.new(remote,7,language:'pl'),listener:0)
assert(actual.include?([6100,-4]))
assert(actual.none? { |id,_| id==1327 })
# A moving air transport uses the second flight recording for a remote
# listener too. Other aircraft retain their original selection of sounds.
assert_equal([1317,1318],cues::EVENTS.fetch(:fly))
assert_equal([1318],cues::EVENTS.fetch(:transport_flight))
assert(cues::MOVEMENT.include?(:transport_flight))
plane=team.send(:lent_unit,1,:air_transport,3)
assert_equal(:ok,team.command(1,1,:move,[plane.id],4))
actual.clear
channel.sent.clear
team.step
host.broadcast(side,'e')
guest.receive(channel.sent.fetch(0).last,'guest')
guest.present(GameRoomPowerEmpires::Soundscape.new(remote,7,language:'pl'),listener:3)
assert(actual.any? { |id,_| id==1318 })
assert(actual.none? { |id,_| id==1317 })
puts 'Power Empires: private native-frame protocol, bounded packets, missing effects and freshness passed.'
