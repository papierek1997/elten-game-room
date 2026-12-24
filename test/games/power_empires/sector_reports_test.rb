# frozen_string_literal: true
require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
map=r::Terrain.new(6,1,types:[:plain]*6,passages:(0...5).map { |s| [s,s+1] })
w=r::World.new(map:map,starts:[0,5],deposits:{})
own=w.send(:lent_unit,0,:infantry,2)
enemy=w.send(:lent_unit,1,:worker,2)
mill=w.send(:create,1,:mill,2)
w.send(:kill,enemy,killer:0)
w.send(:report_secured_sectors)
assert(w.take_events(0).none? { |row| row[1]==:sector_secured },'A surviving enemy building was ignored')
w.send(:convert_entity,mill,0)
w.instance_variable_set(:@tick,w.tick+60)
w.send(:report_secured_sectors)
notes=w.take_events(0)
won=notes.find { |row| row[1]==:sector_secured }
assert(won,'No report after killing the soldier and capturing the building')
assert_equal([[:worker,1],[:mill,1]],won[3])
10.times { w.send(:report_secured_sectors) }
assert(w.take_events(0).none? { |row| row[1]==:sector_secured },'The same cleared sector was announced again')

# A new fight starts a new count; an escape is never a neutralization.
lost=w.send(:lent_unit,1,:worker,2)
escaped=w.send(:lent_unit,1,:worker,2)
w.send(:kill,lost,killer:0)
w.send(:reposition,escaped,4)
w.instance_variable_set(:@tick,w.tick+60)
w.send(:report_secured_sectors)
assert_equal([[:worker,1]],w.take_events(0).find { |row| row[1]==:sector_secured }[3])

# No claim while only shooting from outside the sector, or after losing vision.
w.send(:kill,mill,cancelled:true)
w.send(:reposition,own,0)
target=w.send(:lent_unit,1,:worker,3)
w.send(:sight_spell,0,3,200)
w.send(:kill,target,killer:0)
w.send(:report_secured_sectors)
assert(w.take_events(0).none? { |row| row[1]==:sector_secured })
w.send(:visibility,0,3,-1,:holy_vision)
w.send(:report_secured_sectors)
w.send(:reposition,own,3)
w.send(:report_secured_sectors)
assert(w.take_events(0).none? { |row| row[1]==:sector_secured },'Stale unseen battle was claimed')

hidden=w.send(:lent_unit,1,:worker,5)
w.send(:reposition,own,0)
w.send(:kill,hidden,killer:0)
assert(!w.instance_variable_get(:@sector_battles)[0].key?(5),'Hidden casualty leaked into a future report')

alerts=r::Alerts.new
alerts.ingest(notes,tick:w.tick,audible:false)
alerts.select_channel(:combat)
assert_equal(:sector_secured,alerts.browse(-1)[1])
alerts.select_channel(:alerts)
assert(!alerts.any?,'A victory was presented as an urgent danger')
radio=Object.new; def radio.epoch; 'report'; end
remote=r::RemoteSeat.new(radio)
remote.send(:apply,:alerts,nil,JSON.parse(JSON.generate({'tick'=>w.tick,'notes'=>[won]})))
assert_equal(JSON.parse(JSON.generate([won])).map { |row| row[1]=row[1].to_sym;row },remote.take_notices)
puts 'Sector reports: captured/destroyed counts, survivors, escapes, fog, presence, no duplicates and wire round-trip passed.'
