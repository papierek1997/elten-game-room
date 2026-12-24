require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),starts:[0,3],deposits:{},workers:1)
ship=w.send(:lent_unit,0,:air_transport,0)
6.times { |i| w.send(:board_rider,ship,w.send(:lent_unit,0,i.zero? ? :mage : :archer,0)) }
w.take_events(0)
w.send(:kill,ship,killer:1)
notes=w.take_events(0).select { |row| row[1]==:lost }
assert_equal([:air_transport],notes.map { |row| row[3] },'Destroyed transport enumerated its passengers')
alerts=r::Alerts.new
assert_equal(nil,alerts.ingest(notes,tick:0))
%i[all combat alerts].each do |channel|
  alerts.select_channel(channel)
  assert_equal({air_transport:1},alerts.browse(-1)[3],'Loss waited for speech before entering history')
end
assert_equal(:losses,alerts.ingest([],tick:16)[1])
assert_equal(nil,alerts.ingest(notes,tick:17),'Retransmission duplicated the loss')

# Interleaved same-tick kinds coalesce before the bounded wire queue, too.
200.times { |i| w.send(:notice,0,:lost,0,i.even? ? :archer : :mage) }
notes=w.take_events(0)
assert_equal(2,notes.size)
assert_equal([100,100],notes.map(&:last))
group=r::Alerts.new
group.ingest(notes,tick:0)
assert_equal({archer:100,mage:100},group.browse(-1)[3])
assert_equal(nil,group.browse(-1),'Beginning repeated a grouped loss')

world=r::World.new(map:w.map,starts:[0,3],deposits:{},workers:1)
world.instance_variable_get(:@owned)[1].values.dup.each { |unit| world.send(:kill,unit) }
world.step
wire=r::Match.new(world,%w[A B])
packet=JSON.parse(JSON.generate(wire.query('A','alerts')))
remote=r::RemoteSeat.new(Object.new)
remote.send(:apply,:alerts,nil,packet)
assert_equal(1,remote.take_notices.count { |row| row[1]==:eliminated && row[3]==1 })
assert(world.take_events(1).any? { |row| row[1]==:defeat })
puts 'Casualty notices: transport-only losses, immediate grouped channels, bounded wire aggregation, deduplication and public remote elimination passed.'
