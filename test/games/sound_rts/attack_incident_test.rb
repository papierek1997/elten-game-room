require_relative '../../../lib/sound_rts/world'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
rts=GameRoomRTS
w=rts::World.new(map:rts::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),starts:[0,3],deposits:{},garrisons:[{},{}])
wall=w.send(:create,0,:massive_wall,0,exit_to:1)
w.send(:create,1,:hall,3)
archer=w.send(:lent_unit,1,:archer,0)
archer.plot=wall.plot
notices=[]
400.times { w.step;notices.concat(w.take_events(0)) }
assert_equal(1,notices.count { |r| r[1]==:attack },'Continuous volleys produced repeated alerts')
assert_equal(:ranged,notices.find { |r| r[1]==:attack }[3])
foot=w.send(:lent_unit,1,:infantry,0); foot.plot=wall.plot
20.times { w.step;notices.concat(w.take_events(0)) }
assert_equal(2,notices.count { |r| r[1]==:attack })
assert_equal(:mixed,notices.reverse.find { |r| r[1]==:attack }[3])
w.send(:kill,archer);w.send(:kill,foot)
40.times { w.step;w.take_events(0) }
new_archer=w.send(:lent_unit,1,:archer,0);new_archer.plot=wall.plot
fresh=[]
20.times { w.step;fresh.concat(w.take_events(0)) }
assert_equal(1,fresh.count { |r| r[1]==:attack },'A new battle after a quiet interval lacked its alarm')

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
puts 'Combat incidents: one warning per sustained attack, one mixed-mode change and a new warning after silence passed.'
