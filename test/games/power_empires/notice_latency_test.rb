require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
a=pe::Alerts.new
a.ingest([[0,:built,0,:farm,1]],tick:0)
a.user_input(1)
loss=[1,:lost,0,:mill,1]
assert_equal(nil,a.ingest([loss],tick:1),'Building losses must join the sector window')
a.select_channel(:alerts)
assert_equal([1,:losses,0,{mill:1},1],a.browse(-1),'History waited for automatic speech')
assert_equal(:attack,a.ingest([[2,:attack,1,:ranged,1]],tick:2)&.[](1),'Combat warning waited for the loss window')
assert_equal(:losses,a.ingest([],tick:17)&.[](1))

w=pe::World.new(map:pe::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),starts:[0,3],deposits:{0=>[1,0]},workers:12)
seat=pe::Seat.new(w,0)
workers=seat.roster.select { |r| r[1]==:worker }.map(&:first)
assert_equal(:ok,seat.order(:work,workers,[0,0]))
notes=[]
200.times { w.step; notes.concat(w.take_events(0)) }
assert_equal(1,notes.count { |r| r[1]==:depleted },'Each worker repeated the same depleted deposit')
depletion=notes.find { |r| r[1]==:depleted }
assert(depletion[0]<100,'Depletion was not reported when the final resource was collected')

# A busy remote view cannot spend all three request slots before alerts.
lane=Object.new
def lane.ready; true; end
def lane.epoch; 'latency'; end
def lane.request(type,arg); (@log||=[])<<type; (@n||=0); @n+=1; end
def lane.log; @log; end
def lane.answered?(_); false; end
def lane.pending?(_); true; end
remote=pe::RemoteSeat.new(lane,clock:->{0.0})
remote.instance_variable_set(:@epoch,lane.epoch)
remote.instance_variable_set(:@summary,{tick:0,outcome:nil})
remote.instance_variable_set(:@sequence,0)
remote.instance_variable_set(:@sector,0)
remote.refresh
assert(lane.log.include?('alerts'),'Roster requests starved alerts')
match=pe::Match.new(w,%w[A B])
20.times { |i| w.send(:notice,0,:lost,0,i.even? ? :mill : :farm) }
# Different simulation timestamps distinguish sequential losses.
20.times { |i| w.instance_variable_set(:@tick,w.tick+1);w.send(:notice,0,:lost,0,:mill) }
assert(match.query('A','alerts')['notes'].size>12,'Burst silently discarded all but twelve notices')
puts 'Notice latency: urgent loss, immediate history, bounded combat speech, one depletion, polling priority and full burst passed.'
