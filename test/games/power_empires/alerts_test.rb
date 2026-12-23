require_relative '../../../lib/power_empires/alerts'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
a=GameRoomPowerEmpires::Alerts.new
assert_equal(nil,a.browse(-1))
crowd=400.times.map { [10,:lost,1,:infantry,1] }
crowd += [[10,:built,2,:farm,1],[10,:under_attack,4,:castle,1],[10,:under_attack,4,:castle,1]]
assert_equal([10,:under_attack,4,:castle,2],a.ingest(crowd,tick:10))
assert_equal(nil,a.ingest(crowd,tick:12))
assert_equal(4,a.browse(-1)[2])
assert_equal(2,a.browse(-1)[2])
assert_equal(4,a.browse(1)[2])
assert_equal(nil,a.ingest([[20,:lost,5,:hall,1]],tick:20,audible:false))
assert_equal(nil,a.ingest([],tick:21))
assert_equal(5,a.browse(1)[2])
assert_equal(nil,a.ingest([[18,:built,6,:farm,1]],tick:44))
150.times { |i| a.ingest([[60+i,:lost,i+10,:farm,1]],tick:60+i,audible:false) }
oldest=nil
while (row=a.browse(-1)); oldest=row; end
assert_equal(32,oldest[2],'All events must have a bounded chronological history')
assert_equal(nil,a.browse(-1),'Beginning repeated the oldest event')
a.select_channel(:combat)
oldest=nil
while (row=a.browse(-1)); oldest=row; end
assert_equal(96,oldest[2],'Combat must retain its own bounded history')
a.select_channel(:economy)
assert_equal(6,a.browse(-1)[2],'Combat traffic must not evict economy entries')
assert_equal(2,a.browse(-1)[2])

# The observed PM4 research pair completed 13 ticks apart in the same sector.
b=GameRoomPowerEmpires::Alerts.new
first=[583,:researched,6,:shafts,1];second=[596,:researched,6,:steel,1]
assert_equal(first,b.ingest([first],tick:583))
assert_equal(second,b.ingest([second],tick:596))
b.select_channel(:economy)
assert_equal(second,b.browse(-1))
assert_equal(first,b.browse(-1))
b.ingest([second],tick:597)
assert_equal(second,b.browse(1),'A retransmission must not add another completion')
assert_equal(nil,b.browse(1),'End repeated the newest event')
b.ingest([[600,:queue_failed,6,:farm,1],[600,:no_launch_space,6,:boat,1]],tick:600)
b.select_channel(:alerts)
assert_equal(nil,b.browse(-1),'Production trouble is not an alert-channel event')
b.ingest([[601,:depleted,4,:goldmine,1]],tick:601)
assert_equal(:depleted,b.browse(-1)[1])
b.select_channel(:economy)
assert_equal(:queue_failed,b.browse(1)[1],'Each channel must remember its reading position')
assert_equal(:no_launch_space,b.browse(1)[1])
assert_equal(:combat,b.cycle_channel(1))
assert_equal(:alerts,b.cycle_channel(1))
assert_equal(:all,b.cycle_channel(1))

# Selecting an economy history does not mute immediate combat announcements.
c=GameRoomPowerEmpires::Alerts.new
c.select_channel(:economy)
assert_equal(:attack,c.ingest([[1,:attack,2,:ranged,1]],tick:1)[1])
assert_equal(nil,c.browse(-1))
c.ingest([[2,:researched,0,:shafts,1],[3,:researched,0,:steel,1]],tick:3)
assert_equal(:shafts,c.ingest([],tick:13)[3])
assert_equal(nil,c.ingest([],tick:25),'Economy older than three seconds must remain silent')
assert_equal(nil,c.ingest([[40,:trained,0,:archer,1]],tick:40),'Every recruit should not add automatic speech')
c.select_channel(:economy)
assert_equal(:trained,c.browse(-1)[1],'Completed recruitment must be available in the economy history')
c.select_channel(:alerts)
assert_equal(:attack,c.browse(-1)[1],'Urgent attacks were missing from Alerts')
puts 'Power Empires: separate bounded channels, stable cursors, PM4 research completions, duplicate suppression and independent speech passed.'
