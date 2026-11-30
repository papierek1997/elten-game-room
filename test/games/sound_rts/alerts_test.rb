require_relative '../../../lib/sound_rts/alerts'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
a=GameRoomRTS::Alerts.new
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
assert_equal(5,a.browse(-1)[2])
assert_equal(nil,a.ingest([[18,:built,6,:farm,1]],tick:44))
25.times { |i| a.ingest([[60+i,:lost,i+10,:farm,1]],tick:60+i,audible:false) }
20.times { a.browse(-1) }
assert_equal(19,a.browse(-1)[2])
puts 'Sound RTS: targeted alerts, quiet catch-up, attack priority and bounded sector history passed.'
