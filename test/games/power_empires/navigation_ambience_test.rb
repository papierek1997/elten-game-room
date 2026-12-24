# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/controls'
require_relative '../../../lib/power_empires/soundscape'
require_relative '../../../lib/power_empires/match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
map=GameRoomPowerEmpires::Terrain.new(8,1,types:[:plain,:bridge,:plain,:plain,:plain,:plain,:plain,:plain],
  passages:(0..6).map { |i| [i,i+1] })
w=GameRoomPowerEmpires::World.new(map:map,starts:[0,7],deposits:{},garrisons:[{worker:3,infantry:2},{worker:2}])
s=GameRoomPowerEmpires::Seat.new(w,0)
c=GameRoomPowerEmpires::Controls.new(s)
men=c.directory.fetch(:infantry).map(&:first)
assert(c.directory_select([men[0]]))
c.group(2,remember:true)
c.directory_select([men[1]])
c.group(2,append:true)
c.goto(5)
assert_equal(men,c.group(2))
assert_equal(5,c.sector)
c.goto(1)
assert_equal([],c.group(9))
assert_equal(1,c.sector)
assert_equal([],c.selection,'Recalling an empty group must release the previous army')
assert_equal(men,c.group(2))
assert(!c.directory_select([s.roster.last[0]+1000]))
assert_equal(men,c.selection.map(&:first))
assert(c.focus_selection)
assert_equal(0,c.sector)
c.goto(2)
assert_equal(:ok,c.execute(c.actions.find { |v| v.first==:patrol }))
visited=[]
300.times { w.step; visited << c.selection.first[2] }
assert(visited.chunk_while { |a,b| a==b }.map(&:first).each_cons(5).any? { |seq| seq==[0,1,2,1,0] || seq==[1,2,1,0,1] })
assert_equal(:ok,c.execute(c.actions.find { |v| v.first==:stop }))
here=c.selection.first[2]
10.times { w.step }
assert_equal(here,c.selection.first[2])

# An explicit route can bend around a sector and make a deliberate detour.
# No old waypoint survives X or a replacement order. A rejected addition
# must not disturb any member of the selected group.
walker=GameRoomPowerEmpires::World.new(map:map,starts:[0,7],deposits:{},garrisons:[{infantry:2},{worker:1}])
seat=GameRoomPowerEmpires::Seat.new(walker,0)
ids=seat.roster.select { |row| row[1]==:infantry }.map(&:first)
assert_equal(:ok,seat.order(:advance,ids,3))
assert_equal(:ok,seat.order(:waypoint,ids,1))
assert_equal(:ok,seat.order(:waypoint,ids,4))
assert_equal([:advance,3,2,4],seat.roster.find { |r| r[0]==ids.first }[5])
assert_equal(:sector,seat.order(:waypoint,ids,4))
positions=[]
500.times { walker.step; positions << seat.roster.find { |r| r[0]==ids.first }[2]; break if seat.roster.select { |r| ids.include?(r[0]) }.all? { |r| r[5].nil? } }
assert_equal([0,1,2,3,2,1,2,3,4],positions.chunk_while { |a,b| a==b }.map(&:first))
assert(seat.roster.select { |r| ids.include?(r[0]) }.all? { |r| r[5].nil? })
assert_equal(:ok,seat.order(:waypoint,ids,3))
8.times { |i| assert_equal(:ok,seat.order(:waypoint,ids,i.even? ? 1 : 2)) }
assert_equal(:route_full,seat.order(:waypoint,ids,5))
assert_equal(:ok,seat.order(:move,ids,0))
assert_equal([:move,0],seat.roster.last[5])
assert_equal(:ok,seat.order(:waypoint,ids,1))
assert_equal(:ok,seat.order(:stop,ids))
assert(seat.roster.last[5].nil?)

codes=GameRoomPowerEmpires::Cues::AMBIENT
# Existing network indices must not move when an orc building gets its own sound.
assert_equal(3,codes.index(:farm))
assert_equal(14,codes.index(:meadow))
assert_equal(29,codes.index(:corpse))
assert_equal(30,codes.index(:pig_farm))
assert_equal(0,codes.index(:town))
assert_equal(31,codes.index(:great_hall))
assert_equal(32,codes.index(:barracks))
cues=GameRoomPowerEmpires::Cues
assert_equal((cues::BUILDING_VOICES.values+cues::MOBILE_VOICES.values+cues::TERRAIN_VOICES.values+
  %i[fire fire_low own_zombie corpse]).uniq.sort,codes.sort)
assert(cues::BANKS.values.all? { |bank| (cues::EXTRA_IDS-bank).empty? })
assert_equal([], [1050,1064,1307,1308,1321,1327]&cues::ALL_IDS)
pig=w.send(:create,0,:pig_farm,0)
assert(!w.ambient_sources(1,0).any? { |_,c,_| codes[c]==:pig_farm })
f1=w.send(:create,0,:farm,0)
f2=w.send(:create,0,:farm,0,unfinished:true)
w.send(:create,1,:forge,7)
rows=-> { w.ambient_sources(0,0) }
assert(rows.call.include?([0,codes.index(:pig_farm),pig.plot]))
assert(rows.call.include?([0,codes.index(:farm),f1.plot]))
assert(!rows.call.include?([0,codes.index(:farm),f2.plot]))
# A nearly destroyed building has a different noise. Finish actual building
# work to check that this healthy farm starts its hum only after completion.
builder=w.instance_variable_get(:@entities).values.find { |u| u.seat==0 && u.kind==:worker }
builder.plot=f2.plot
GameRoomPowerEmpires::World::BUILDINGS[:farm][2].times { w.send(:do_work,builder,[:build,f2.id]) }
assert(rows.call.include?([0,codes.index(:farm),f2.plot]))
assert(f1.plot!=f2.plot,'Two finished farms in one square need different acoustic positions')
assert(!w.ambient_sources(0,7).any? { |_,k| codes[k]==:forge || codes[k]==:town })
match=GameRoomPowerEmpires::Match.new(w,%w[Blue Red])
assert_equal(rows.call,match.view('Blue',sector:0)['ambient'])
assert(!match.view('watcher',sector:0).key?('ambient'))
# In a saturated sector the eight available voices must change with the
# listener's actual position, locally and over the private guest channel.
crowded=GameRoomPowerEmpires::World.new(map:map,starts:[0,7],deposits:{})
points=(-4..4).map { |i| GameRoomPowerEmpires::Terrain.point(i*10,0) }
points.each { |p| crowded.send(:create,0,:farm,0).plot=p }
crowd_match=GameRoomPowerEmpires::Match.new(crowded,%w[Blue Red])
[-1,1].each do |side|
  ear=GameRoomPowerEmpires::Terrain.point(33*side,0)
  sounds=crowded.ambient_sources(0,0,ear)
  plots=sounds.filter_map { |_,voice,plot| plot if codes[voice]==:farm }
  near,far=side<0 ? [points.first,points.last] : [points.last,points.first]
  assert(plots.include?(near) && !plots.include?(far),'Close-up lost the nearer farm')
  assert_equal(sounds,crowd_match.query('Blue','sector',[0,0,ear])['ambient'])
  assert(!crowd_match.query('Spectator','sector',[0,0,ear]).key?('ambient'))
end
assert_equal(nil,crowd_match.query('Blue','sector',[0,0,10201]))

voices_world=GameRoomPowerEmpires::World.new(map:map,starts:[0,3,7],deposits:{},garrisons:[{infantry:1},{},{}])
voices_world.send(:create,1,:farm,1)
zombie=voices_world.send(:create,0,:zombie,0)
own=voices_world.ambient_sources(0,0)
other=voices_world.ambient_sources(1,0)
assert(own.include?([0,codes.index(:own_zombie),zombie.plot]))
assert(other.include?([0,codes.index(:zombie),zombie.plot]))
fallen=voices_world.instance_variable_get(:@entities).values.find { |u| u.seat==0 && u.kind==:infantry }
voices_world.send(:kill,fallen)
assert(voices_world.take_activity(0).include?([0,:own_loss,fallen.plot]))
assert(voices_world.take_activity(1).include?([0,:other_loss,fallen.plot]))
assert_equal([],voices_world.take_activity(2))
assert(voices_world.ambient_sources(1,0).include?([0,codes.index(:corpse),fallen.plot]))
assert(!voices_world.ambient_sources(2,0).any? { |_,cue,_| codes[cue]==:corpse })
site=voices_world.send(:create,0,:farm,0,unfinished:true)
builder=voices_world.send(:create,0,:worker,0); builder.plot=site.plot
GameRoomPowerEmpires::World::BUILDINGS[:farm][2].times { voices_world.send(:do_work,builder,[:build,site.id]) }
assert(voices_world.take_activity(0).include?([0,:own_complete,site.plot]))
assert(voices_world.take_activity(1).include?([0,:other_complete,site.plot]))
assert_equal([],voices_world.take_activity(2))
[%w[cs 11310 11200],%w[en 1310 1200],%w[pl 1051]].each do |lang,death,ready|
  heard=[]; sink=Object.new; sink.define_singleton_method(:play) { |id,*_,**_| heard<<id; true }
  mixer=GameRoomPowerEmpires::Soundscape.new(sink,8,language:lang)
  mixer.render([[0,:own_loss,fallen.plot]],tick:0,listener:0)
  mixer.render([[0,:own_complete,site.plot]],tick:1,listener:0)
  assert_equal([death,ready].compact.map(&:to_i),heard)
end
sound=Struct.new(:pan,:position,:volume,:plays,:closed) do
  def play; self.plays=(plays||0)+1; end
  def stop; end
  def close; self.closed=true; end
end
opened=[]
host=Object.new
host.define_singleton_method(:create_sound_from_asset) do |name,loop:false|
  h=sound.new
  opened << [name,loop,h]
  h
end
# Follow completed buildings from the private guest view to the audio host.
# Check both barracks and their separate positions within the eight-source budget.
halls=GameRoomPowerEmpires::World.new(map:map,starts:[0,7],deposits:{},garrisons:[{worker:1},{worker:1}])
town=halls.instance_variable_get(:@entities).values.find { |u| u.seat==0 && u.kind==:hall }
great=halls.send(:create,0,:great_hall,0)
keep=halls.send(:create,0,:keep,0)
castle=halls.send(:create,0,:castle,0)
barracks=halls.send(:create,0,:barracks,0)
orc=halls.send(:create,0,:orc_barracks,0)
unfinished=halls.send(:create,0,:barracks,0,unfinished:true)
visible=GameRoomPowerEmpires::Match.new(halls,%w[Blue Red]).view('Blue',sector:0)['ambient']
assert(visible.include?([0,codes.index(:town),town.plot]))
assert(visible.include?([0,codes.index(:great_hall),great.plot]))
assert(visible.include?([0,codes.index(:keep),keep.plot]))
assert(visible.include?([0,codes.index(:castle),castle.plot]))
assert(visible.include?([0,codes.index(:barracks),barracks.plot]))
assert(visible.include?([0,codes.index(:barracks),orc.plot]))
assert(!visible.include?([0,codes.index(:barracks),unfinished.plot]))
assert(!halls.ambient_sources(1,0).any? { |_,code,_| codes[code]==:barracks })
assert_equal([6116,6117,6118,6119,6120,6121],%i[town keep castle barracks great_hall workshop].flat_map { |cue| cues::EVENTS.fetch(cue) })
hbank=GameRoomPowerEmpires::Bank.new(host)
hbank.warm(cues::ALL_IDS.size)
initial=opened.size
hmix=GameRoomPowerEmpires::Soundscape.new(hbank,8,rng:Random.new(2))
0.upto(85) { |t| hmix.ambience(visible,tick:t,listener:0); hbank.warm(3) }
(6116..6120).each do |id|
  voice=opened.drop(initial).find { |asset,looped,_| asset=="power_empires_#{id}" && !looped }
  assert(voice && voice.last.plays.to_i.positive?)
end
assert_equal(2,opened.drop(initial).count { |asset,_,voice| asset=='power_empires_6119' && voice.plays.to_i.positive? })
# Check the workshop in a separate sector to stay inside the source budget.
workshop=halls.send(:create,0,:workshop,7)
shop_view=GameRoomPowerEmpires::Match.new(halls,%w[Blue Red]).view('Blue',sector:7)['ambient']
assert(shop_view.include?([7,codes.index(:workshop),workshop.plot]))
86.upto(171) { |t| hmix.ambience(shop_view,tick:t,listener:7); hbank.warm(3) }
assert(opened.drop(initial).any? { |asset,looped,v| asset=='power_empires_6121' && !looped && v.plays.to_i.positive? })
hmix.quiet_ambient
assert(opened.drop(initial).all? { |_,_,v| v.closed })
hbank.close

bank=GameRoomPowerEmpires::Bank.new(host)
bank.warm(GameRoomPowerEmpires::Cues::ALL_IDS.size)
base=opened.size
mix=GameRoomPowerEmpires::Soundscape.new(bank,8,rng:Random.new(1))
0.upto(85) do |t|
  mix.ambience(rows.call,tick:t,listener:t<70 ? 0 : 2)
  bank.warm(3)
end
voices=opened.drop(base)
farms=voices.select { |name,_,_| name=='power_empires_6122' }.map(&:last)
assert_equal(2,farms.size)
pig_voices=voices.select { |name,_,_| name=='power_empires_6115' }
assert_equal(1,pig_voices.size)
assert(!pig_voices.first[1] && pig_voices.first.last.plays.to_i.between?(1,3))
assert(farms.all? { |v| v.plays.to_i.between?(1,3) })
# From two squares away both farms are at the extreme left in stereo. Return
# to their own square before comparing the directions of their separate plots.
mix.ambience(rows.call,tick:86,listener:0)
assert(farms[0].pan!=farms[1].pan)
water=voices.find { |name,loop,_| name=='power_empires_1065' && loop }.last
assert_equal(1,water.plays,'A moving listener restarted the river')
w.send(:kill,f1)
mix.ambience(rows.call,tick:87,listener:0)
assert_equal(1,farms.count(&:closed))
mix.ambience(rows.call,tick:88,listener:0,audible:false)
assert(voices.all? { |_,_,v| v.closed })
bank.close

# ELTEN's front axis points towards negative Z. Check both sound paths in
# all four directions, and a centred non-positional effect after combat.
spatial=Class.new(sound) do
  attr_accessor :spatial_position
  def spatial?; !spatial_position.nil?; end
  def despatialize; self.spatial_position=nil; end
end
h={}
program=Object.new
program.define_singleton_method(:game_room_hrtf?) { |_| true }
program.define_singleton_method(:create_sound_from_asset) { |name,loop:false| h[name]=spatial.new }
previous=GameRoomSpatialSound.instance_variable_get(:@engine_ready)
begin
  GameRoomSpatialSound.instance_variable_set(:@engine_ready,true)
  directional=GameRoomPowerEmpires::Bank.new(program)
  directional.warm(GameRoomPowerEmpires::Cues::ALL_IDS.size)
  calls=GameRoomPowerEmpires::Soundscape.new(directional,5)
  {7=>[0,0,-1],11=>[-1,0,0],13=>[1,0,0],17=>[0,0,1]}.each_with_index do |(source,expected),i|
    assert(calls.render([[source,:mine]],tick:i*10,listener:12).any?)
    xx,_,zz=expected
    z=(zz-0.375)/2
    d=[1.0,Math.sqrt(xx*xx+z*z)].max
    assert_equal([xx/d,0,z/d],h.fetch('power_empires_1038').spatial_position)
  end
  calls.signal(:mine)
  assert_equal(nil,h.fetch('power_empires_1038').spatial_position)
  directional.ambient(:river,1065,0,-1,0.5,looped:true,start:true)
  directional.warm(1)
  assert(directional.ambient(:river,1065,0,-1,0.5,looped:true,start:true))
  assert_equal([0,0,-1],h.fetch('power_empires_1065').spatial_position)
ensure
  directional&.close
  GameRoomSpatialSound.instance_variable_set(:@engine_ready,previous)
end
puts 'RTS: individual, group and patrol orders; private local/remote landmarks, separate voices, movement and silence passed.'
