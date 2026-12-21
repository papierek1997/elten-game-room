require_relative '../../../lib/power_empires/world'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
w=pe::World.new(map:pe::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),starts:[0,3],deposits:{},garrisons:[{},{}])
wall=w.send(:create,0,:massive_wall,0,exit_to:1)
w.send(:create,1,:hall,3)
archer=w.send(:lent_unit,1,:archer,0)
archer.plot=wall.plot
notices=[]
400.times { w.step;notices.concat(w.take_events(0)) }
assert_equal(1,notices.count { |r| r[1]==:attack },'Continuous volleys produced repeated alerts')
assert_equal(:ranged,notices.find { |r| r[1]==:attack }[3])
assert_equal(true,notices.find { |r| r[1]==:attack }[5],'First attack needs priority')
foot=w.send(:lent_unit,1,:infantry,0); foot.plot=wall.plot
20.times { w.step;notices.concat(w.take_events(0)) }
assert_equal(2,notices.count { |r| r[1]==:attack })
assert_equal(:mixed,notices.reverse.find { |r| r[1]==:attack }[3])
assert_equal(nil,notices.reverse.find { |r| r[1]==:attack }[5],'A weapon change in a continuous fight is not a new priority alarm')
w.send(:kill,archer);w.send(:kill,foot)
40.times { w.step;w.take_events(0) }
new_archer=w.send(:lent_unit,1,:archer,0);new_archer.plot=wall.plot
fresh=[]
20.times { w.step;fresh.concat(w.take_events(0)) }
assert_equal(1,fresh.count { |r| r[1]==:attack },'A new battle after a quiet interval lacked its alarm')
assert_equal(nil,fresh.find { |r| r[1]==:attack }[5],'Ten seconds of silence must not reset priority')

# Every shot may miss for longer than the old incident timeout. The first
# attempt still warns immediately and continued attempts keep one incident.
w.send(:kill,new_archer)
40.times { w.step;w.take_events(0) }
def w.shot_hits?(*,**); false; end
inaccurate=w.send(:lent_unit,1,:archer,0);inaccurate.plot=wall.plot
before=wall.hp
misses=[]
200.times { w.step;misses.concat(w.take_events(0)) }
assert_equal(before,wall.hp)
assert_equal(1,misses.count { |row| row[1]==:attack },'Misses delayed or repeated the incident alarm')
assert(misses.find { |row| row[1]==:attack }[0]<=w.tick-190,'Warning waited for a hit')

# Boundary checks use the production incident path. Every attack updates the
# timestamp, even if its unchanged mode suppresses an additional notice.
history=Array.new(w.seats) { {} }
emit=->(tick,sector=0,mode=2) do
  w.instance_variable_set(:@tick,tick)
  w.send(:combat_incidents,{[0,sector]=>mode},history,:attack)
  w.take_events(0).select { |row| row[1]==:attack }
end
assert_equal(true,emit.call(1000).first[5])
assert_equal([],emit.call(1001))
assert_equal(nil,emit.call(1240).first[5],'239 quiet ticks are shorter than sixty seconds')
assert_equal(true,emit.call(1480).first[5],'Exactly sixty seconds must reset opening priority')
assert_equal(true,emit.call(1481,1).first[5],'Each sector has an independent quiet window')

# Serialize the authority response just as a remote participant receives it.
require_relative '../../../lib/power_empires/remote_seat'
remote=pe::RemoteSeat.new(Object.new)
row=emit.call(1720).first
packet=JSON.parse(JSON.generate({'tick'=>1720,'notes'=>[row]}))
remote.send(:apply,:alerts,nil,packet)
assert_equal([row],remote.take_notices,'The network dropped first-attack priority')
packet['notes']=[[1720,'built',0,'farm',1,true]]
remote.send(:apply,:alerts,nil,packet)
assert_equal([[1720,:built,0,:farm,1]],remote.take_notices,'Unrelated notices must not gain attack priority')
puts 'Combat incidents: one warning per sustained attack, one mixed-mode change and a new warning after silence passed.'
