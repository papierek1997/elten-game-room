# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),starts:[0,3],deposits:{})
archer=w.send(:lent_unit,0,:archer,1)
house=w.send(:create,1,:farm,1)
w.instance_variable_get(:@known)[0][:incendiary]=true
12.times { w.send(:ignite,archer,house) }
assert_equal(3,w.instance_variable_get(:@fires)[house.id][:level])
assert_equal(1,w.take_events(1).count { |e| e[1]==:fire },'Fire escalations repeated the same alarm')
36.times { w.instance_variable_set(:@tick,w.tick+1);w.send(:advance_fires) }
assert(!w.instance_variable_get(:@fires).key?(house.id))
3.times { w.send(:ignite,archer,house) }
assert_equal(1,w.take_events(1).count { |e| e[1]==:fire },'A new fire after extinction was silenced')

w=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),starts:[0,3],deposits:{})
w.send(:lent_unit,0,:archer,1)
w.send(:remember_sector_presence)
5.times do |i|
  w.instance_variable_set(:@tick,100+i*70)
  victim=w.send(:lent_unit,1,:worker,1)
  w.send(:record_sector_exchange,0,1,1,1)
  w.send(:kill,victim,killer:0)
  w.instance_variable_set(:@tick,w.tick+60)
  w.send(:report_secured_sectors)
end
notes=w.take_events(0)
assert(notes.none? { |e| %i[sector_defended sector_secured].include?(e[1]) },'Passing civilians became a new defended sector')
assert(notes.any? { |e| e[1]==:sector_progress },'The anti-spam rule hid ongoing kills')
puts 'Post-battle feedback: one fire onset, renewed fire and honest minute reports for passing targets passed.'
