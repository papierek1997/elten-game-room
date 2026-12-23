require_relative '../../../lib/power_empires/radio'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pipe=Class.new do
  attr_reader :sent,:inbox,:opts
  def initialize; @sent=[];@inbox=[];end
  def enable_events(mode,**opts); @opts=opts;end
  def tick; end
  def epoch; 'same-relay'; end
  def connected?; true; end
  def send_event(packet,only:); @sent<<[only,JSON.parse(packet)['d']];true;end
  def take_events; @inbox.shift(@inbox.size);end
  def take_packets; {};end
end.new
clock=0.0
guest=GameRoomPowerEmpires::Radio.new(pipe,match_key:'private',owner:'Alice',viewer:'Bob',clock:->{clock})
guest.tick
assert_equal(true,pipe.opts[:membership_sequences])
id=guest.request('hello')
recipient,req=pipe.sent.last
assert_equal('Alice',recipient)
reply={'request'=>id,'client'=>req['client'],'reply'=>'hello','data'=>{'seat'=>1}}
pipe.inbox << ['Third',{'d'=>reply}]
pipe.inbox << ['Alice',{'d'=>reply.merge('client'=>'not-the-same-id')}]
guest.tick
assert(guest.pending?(id))
clock=30.0
pipe.inbox << ['Alice',{'d'=>reply}]
guest.tick
assert_equal({'seat'=>1},guest.take(id))
pipe.inbox << ['Alice',{'d'=>reply.except('reply')}]
guest.tick
assert(!guest.answered?(id),'An incomplete reply recreated an already consumed answer')
assert_equal(nil,guest.request('order','x'*1400),'An oversized local request raised or occupied a queue slot')
absent=guest.request('sector',[1,0])
clock+=30.0
guest.tick
assert(!guest.pending?(absent))
assert(!guest.answered?(absent))
# Real eight-building page: every crypt is both training and has the next
# necromancer queued. This crosses the relay limit without a made-up blob.
r=GameRoomPowerEmpires
land=r::Terrain.new(5,1,types:[:plain]*5,passages:[[0,1],[1,2],[2,3],[3,4]])
world=r::World.new(map:land,starts:[0,4],deposits:{},workers:1,gold:9000,wood:9000)
make=->(k){world.send(:create,1,k,4)}
4.times { make.call(:farm) }
make.call(:castle);make.call(:temple)
crypts=12.times.map { make.call(:crypt).id }
assert_equal(:ok,world.command(1,1,:formation,crypts,[6,0]))
assert_equal(:ok,world.command(1,2,:train,crypts,:necromancer))
assert_equal(:ok,world.command(1,3,:train_once,crypts,:necromancer))
match=r::Match.new(world,%w[Alice Bob])
link=pipe.class.new
host=r::Radio.new(link,match_key:'m'*96,owner:'Alice',viewer:'Alice',authority:match,clock:->{clock})
host.tick
range=[crypts.first-1,crypts.last]
expected=JSON.parse(JSON.generate(match.query('Bob','units',range)))
id=guest.request('units',range)
link.inbox<<['Bob',{'d'=>pipe.sent.last.last}]
host.tick
parts=link.sent.map(&:last)
assert(parts.size>1 && parts.all? { |body| body['part'] && body['request']==id },'The dense roster was dropped instead of being delivered privately')
parts[1..].reverse_each { |body| pipe.inbox<<['Alice',{'d'=>body}] }
pipe.inbox<<['Alice',{'d'=>parts.last}]
pipe.inbox<<['Third',{'d'=>parts.first}]
guest.tick
assert(guest.pending?(id) && !guest.answered?(id),'An incomplete reply or another sender finished the sweep')
pipe.inbox<<['Alice',{'d'=>parts.first}]
guest.tick
assert_equal(expected,guest.take(id))
assert(!guest.pending?(id))
# Small normal queries still cost just one request and one response.
before=link.sent.size
id=guest.request('factory',crypts.first)
link.inbox<<['Bob',{'d'=>pipe.sent.last.last}]
host.tick
assert_equal(before+1,link.sent.size)
assert(link.sent.last.last.key?('data') && !link.sent.last.last.key?('part'))
puts 'Power Empires: sender and client correlation, delayed native delivery, expiry and packet size passed.'
