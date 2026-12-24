require_relative '../../../lib/power_empires/soundscape'
require_relative '../../../lib/power_empires/world'
require_relative '../../../lib/power_empires/scenarios'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
sound = Class.new do
  attr_accessor :pan, :volume, :position
  attr_reader :plays, :closed
  def play; @plays=(@plays||0)+1; end
  def close; @closed=true; end
end
host = Object.new
handles = {}
host.define_singleton_method(:create_sound_from_asset) { |name| handles[name]=sound.new }
bank = GameRoomPowerEmpires::Bank.new(host)
assert_equal(false,bank.warm(2))
assert_equal(2,handles.size)
assert_equal(true,bank.warm(GameRoomPowerEmpires::Cues::ALL_IDS.size))
assert_equal(47,GameRoomPowerEmpires::Cues::MOD_IDS.size)
assert_equal(43,GameRoomPowerEmpires::Cues::ACTIVE_MOD_IDS.size)
assert([1050,1064,1307,1308,1321,1327].none? { |id| handles.key?("power_empires_#{id}") })
assert_equal(GameRoomPowerEmpires::Cues::BANKS.fetch('en').size,handles.size)
assert([1008,1012,1301,1302,1346,1350].all? { |id| handles.key?("power_empires_#{id}") })
assert_equal([],bank.missing)
mix = GameRoomPowerEmpires::Soundscape.new(bank,15,rng:Random.new(9))
marker=handles.fetch('power_empires_1003')
mix.mark_target(GameRoomPowerEmpires::Terrain.point(-32,0))
assert(marker.pan<0)
mix.mark_target(GameRoomPowerEmpires::Terrain.point(32,0))
assert(marker.pan>0)
mix.mark_target(nil)
assert_equal(2,marker.plays,'A location without a known point must not invent a marker')
# Same distance in front, behind, left and right. Upstream halves both
# channels behind the ear and does not attenuate the Tab marker by range.
stereo=GameRoomPowerEmpires::Stereo
assert_in_delta=->(a,b){ assert((a-b).abs<1e-8) }
assert_in_delta.call(stereo.mix(0,1,12).last*2,stereo.mix(0,-1,12).last)
assert_in_delta.call(stereo.mix(1,0,12).last,1.0/12)
assert_in_delta.call(stereo.mix(-1,0,12).first,-1.0)
assert_in_delta.call(stereo.mix(3,0,12,no_distance:true).last,1.0)
assert(!mix.respond_to?(:inspect_sector),'Spoken map inspection must not launch a second unpositioned building sound')
noise = [[4,:melee],[3,:melee],[10,:attack_alert],[1,:build],[1,:production],[13,:sail],[0,:foo]]*2000
first = mix.render(noise,tick:0,listener:0)
assert_equal(:attack_alert,first[0][2])
assert(first.size <= 8)
assert_equal(first.size,first.map { |r| r[1,2] }.uniq.size)
assert(first.none? { |r| [:sail,:foo].include?(r[2]) })
assert_equal([],mix.render(noise,tick:0,listener:0))
assert_equal([],mix.render([[10,:attack_alert]],tick:1,listener:0))
assert_equal([],mix.render(noise,tick:12,listener:0,audible:false))
assert(mix.render([[0,:melee]],tick:13,listener:0).first.last.between?(1039,1041))
bank.close
assert(handles.values.all?(&:closed))

# Notices duck already playing and newly started effects, then restore them
# on the ordinary warm-up tick even when no files need loading.
now=0.0
duck=GameRoomPowerEmpires::Bank.new(host,ids:[1200,1100],clock:->{now})
duck.warm(2)
duck.play(1200,0,0.8)
duck.protect_notice
assert_in_delta.call(handles.fetch('power_empires_1200').volume,0.16)
duck.play(1100,0,0.5)
assert_in_delta.call(handles.fetch('power_empires_1100').volume,0.1)
now=2.1
duck.warm(0)
assert_in_delta.call(handles.fetch('power_empires_1200').volume,0.8)
assert_in_delta.call(handles.fetch('power_empires_1100').volume,0.5)
duck.close

# A real shift at a mine: the distant player and a spectator never hear it.
land = GameRoomPowerEmpires::Terrain.new(7,1,types:[:plain]*7,passages:(0...6).map { |s| [s,s+1] })
w = GameRoomPowerEmpires::World.new(map:land,starts:[0,6],deposits:{0=>[40,0]})
w.command(0,1,:work,[w.owned(0)[1].first],[0,0])
w.step
mines=w.take_activity(0)
assert(!mines.empty? && mines.all? { |s,cue,_| s==0 && cue==:mine })
assert_equal(mines.size,mines.uniq.size,'Identical mine position was sent twice')
assert_equal([],w.take_activity(1))
assert_equal([],w.take_activity(2))
assert_equal([],w.take_activity(0))
workers=w.owned(0).select { |_,k| k==:worker }.map(&:first)
assert_equal(:ok,w.command(0,2,:auto_gather,workers,false))
assert_equal(:ok,w.command(0,3,:stop,workers))
20.times { w.step }
assert(w.take_activity(0).none? { |_s,k| k == :mine },'Do not play stale activity on return')

w2=GameRoomPowerEmpires::World.new(map:land,starts:[0,6],deposits:{},garrisons:[{infantry:3},{infantry:3}])
w2.step
assert_equal(:ok,w2.command(0,1,:advance,[2,3,4],3))
assert_equal(:ok,w2.command(1,1,:advance,[6,7,8],3))
w2.step
assert(w2.take_activity(0).any? { |s,c,p| s==0 && c==:walk && p.between?(0,10200) },'A group taking its first step on tick 2 stayed silent')
horns=[]
180.times { w2.step; horns.concat(w2.take_activity(0).select { |_s,cue| cue==:attack_alert }); break unless horns.empty? }
assert_equal([[3,:attack_alert]],horns.map { |r| r.take(2) }.uniq)

# The alert arrives first, not just after the burst. The buffer feeding the
# mixer and network must preserve it too, or prioritizing the final mix is
# already too late. QTY is intentionally above the one-datagram budget.
# No automatic workers: this test injects its own sounds to check expiration.
busy=GameRoomPowerEmpires::World.new(**GameRoomPowerEmpires::Scenarios.skirmish(:crossroads,2).merge(garrisons:[{},{}]))
quiet=%i[walk walk_wood walk_forest walk_gravel wind forest meadow farm mill siege_move
  siege_hit sail hoof fly lake marsh river passage bridge]
visible=(0...225).select { |s| busy.visible?(0,s) }
burst=visible.product(quiet)
assert(burst.size>48)
busy.send(:record_sound,0,[0,:building_alert])
burst.each { |pair| busy.send(:record_sound,0,pair) }
received=busy.take_activity(0)
assert(received.include?([0,:building_alert]),'Footsteps erased a settlement alarm before it reached the mixer')
assert_equal(48,received.size)
assert_equal([],busy.take_activity(1))
4.times { busy.step }
burst.first(48).each { |pair| busy.send(:record_sound,0,[pair[0],pair[1]]) }
4.times { busy.step }
busy.send(:record_sound,0,[0,:walk])
assert_equal([[0,:walk]],busy.take_activity(0),'Expired sounds must not displace fresh sounds')
# A muted terrain loop must start again, exactly once, if re-enabled
# without moving the listener to another sector.
enabled=true
voices=[]
host.define_singleton_method(:game_room_sound_enabled?) { |_| enabled }
host.define_singleton_method(:create_sound_from_asset) { |_,loop:| voices<<sound.new; voices.last }
terrain_bank=GameRoomPowerEmpires::Bank.new(host,ids:[])
recorded=[]
terrain_bank.recorder=Object.new
terrain_bank.recorder.define_singleton_method(:field) { |kind,data| recorded<<[kind,data['key']] }
terrain_mix=GameRoomPowerEmpires::Soundscape.new(terrain_bank,15)
water=[[0,GameRoomPowerEmpires::Cues::AMBIENT.index(:river),GameRoomPowerEmpires::Terrain.point(0,0)]]
run=->(tick) { terrain_mix.ambience(water,tick:tick,listener:0); terrain_bank.warm }
3.times { |t| run.call(t) }
assert_equal(1,voices.first.plays)
enabled=false
run.call(3)
assert(voices.first.closed)
enabled=true
5.times { |i| run.call(i+4) }
assert_equal(2,voices.size)
assert_equal(1,voices.last.plays,'Re-enabled loop remained silent')
terrain_bank.close
assert_equal([['ambient',1],['drop',1],['ambient',2],['drop',2]],recorded)
puts 'Power Empires: bounded ambient/battle mix, owner visibility and pool lifecycle passed.'
