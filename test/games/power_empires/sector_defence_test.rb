# frozen_string_literal: true
require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../../lib/power_empires/alerts'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
map=r::Terrain.new(6,1,types:[:plain]*6,passages:(0...5).map { |s| [s,s+1] })
w=r::World.new(map:map,starts:[0,5,1],teams:[0,1,0],deposits:{},garrisons:[{},{},{}])
own=w.send(:lent_unit,2,:infantry,2)
w.send(:remember_sector_presence)
enemy=w.send(:lent_unit,1,:worker,2)
w.send(:record_sector_exchange,1,2,2,2)
w.send(:kill,enemy,killer:2)
at=->(tick) { w.instance_variable_set(:@tick,tick); w.send(:report_secured_sectors); w.take_events(0) }
assert(at.call(59).none? { |row| row[1]==:sector_defended },'Defence reported before 15 seconds of peace')
notes=at.call(60)
report=notes.find { |row| row[1]==:sector_defended }
assert(report,'Allied troops present before the enemy arrived were not treated as defenders')
assert_equal([[:worker,1]],report[3])
assert(at.call(61).none? { |row| row[1]==:sector_defended },'Defence repeated without another fight')

# Enemy-controlled territory remains a conquest, even if a friendly soldier
# survives there before the final casualty is counted.
w.send(:reposition,own,0)
target=w.send(:lent_unit,1,:worker,3)
w.send(:remember_sector_presence)
w.send(:reposition,own,3)
w.send(:remember_sector_presence)
w.send(:record_sector_exchange,2,3,1,3)
w.send(:kill,target,killer:2)
assert(at.call(121).any? { |row| row[1]==:sector_secured && row[2]==3 })

# Shots across a sector boundary reset BOTH ends' quiet clock, even when
# every arrow misses. Exercise the production combat loop, not just notices.
w.send(:remember_sector_presence)
victim=w.send(:lent_unit,1,:worker,3)
w.send(:kill,victim,killer:2)
archer=w.send(:lent_unit,1,:archer,4)
archer.plot=r::Terrain.point(-49,0); own.plot=r::Terrain.point(49,0)
def w.shot_hits?(*,**); false; end
at.call(170)
w.send(:combat)
assert(at.call(181).none? { |row| %i[sector_secured sector_defended].include?(row[1]) },'Adjacent fire was ignored')
w.send(:kill,archer,cancelled:true)
assert(at.call(230).any? { |row| row[1]==:sector_defended && row[2]==3 })

# Continuous fire and changes of weapon class do not create new waves.
raids=->(tick) do
  w.instance_variable_set(:@tick,tick)
  w.send(:record_sector_exchange,1,4,2,3)
  w.send(:record_sector_exchange,1,4,0,3)
  w.take_events(0).select { |row| row[1]==:sector_harassed }
end
(300..700).step(6) { |tick| assert(raids.call(tick).empty?,'A continuous attack became harassment') }
assert(raids.call(740).empty?)
assert(raids.call(780).empty?)
warning=raids.call(820)
assert_equal(1,warning.size,'Three separate waves did not produce one harassment alert')
assert(raids.call(860).empty?,'Harassment repeated before 30 seconds')
assert(raids.call(900).empty?)
assert_equal(1,raids.call(940).size,'Ongoing repeated attacks lacked the 30-second reminder')
victim=w.send(:lent_unit,1,:worker,3)
w.send(:kill,victim,killer:2)
assert(at.call(1000).none? { |row| row[1]==:sector_defended },'Repeated defended message survived a harassment alert')
assert(at.call(1200).none? { |row| row[1]==:sector_harassed },'Quiet time generated harassment')
assert(raids.call(1201).empty?,'Old waves survived outside the one-minute window')
assert(w.instance_variable_get(:@sector_raids)[0][3][:starts].size<=3)

alerts=r::Alerts.new
alerts.ingest([report,*warning],tick:820,audible:false)
alerts.select_channel(:alerts)
assert_equal(:sector_harassed,alerts.browse(-1)[1])
alerts.select_channel(:combat)
assert_equal(:sector_harassed,alerts.browse(-1)[1])
radio=Object.new; def radio.epoch; 'defence'; end
remote=r::RemoteSeat.new(radio)
remote.send(:apply,:alerts,nil,JSON.parse(JSON.generate({'tick'=>820,'notes'=>[report,*warning]})))
assert_equal(JSON.parse(JSON.generate([report,*warning])).map { |row| row[1]=row[1].to_sym;row },remote.take_notices)
puts 'Sector defence: pre-battle allies, conquest, 15-second quiet boundary, adjacent misses, distinct raids, reminder limit and remote channels passed.'
