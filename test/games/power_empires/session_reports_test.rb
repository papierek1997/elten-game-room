# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/alerts'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(6,1,types:[:plain]*6,passages:(0...5).map { |s| [s,s+1] }),starts:[0,5],deposits:{})
own=w.send(:lent_unit,0,:archer,2)
enemy=w.send(:lent_unit,1,:worker,2)
w.send(:kill,enemy,killer:0)
events=[]
# More than a minute of exchanges with no 15-second quiet period. The
# ordinary attack incident stays alive; its spam limiter must not hide kills.
(1..260).each do |tick|
  w.instance_variable_set(:@tick,tick)
  w.send(:record_sector_exchange,0,2,1,2)
  w.send(:report_secured_sectors)
  events.concat(w.take_events(0))
end
reports=events.select { |row| row[1]==:sector_progress }
assert_equal(1,reports.size)
assert_equal(240,reports.first[0])
assert_equal([[:worker,1]],reports.first[3])
another=w.send(:lent_unit,1,:archer,2)
w.send(:kill,another,killer:0)
(261..500).each do |tick|
  w.instance_variable_set(:@tick,tick)
  w.send(:record_sector_exchange,0,2,1,2)
  w.send(:report_secured_sectors)
  events.concat(w.take_events(0))
end
assert_equal([[:archer,1]],events.select { |row| row[1]==:sector_progress }.last[3])
w.instance_variable_set(:@tick,560);w.send(:report_secured_sectors)
final=w.take_events(0).find { |row| row[1]==:sector_secured }
assert_equal([[:worker,1],[:archer,1]],final[3],'The final report omitted previously announced casualties')
a=r::Alerts.new
a.ingest([reports.first],tick:240)
assert_equal(:sector_progress,a.browse(-1)[1])

# A minute report can empty the delta during repeated raids, but must not
# discard the engagement total before the repeated-attack period expires.
battle={counts:{},total:{archer:11},reported:600,last:600,defended:true,incoming:true}
w.instance_variable_get(:@sector_battles)[0][2]=battle
w.instance_variable_get(:@sector_raids)[0][2]={starts:[500,550,600],last:600,warned:600}
w.instance_variable_set(:@tick,660);w.send(:report_secured_sectors)
assert_equal(battle,w.instance_variable_get(:@sector_battles)[0][2])
w.instance_variable_set(:@tick,841);w.send(:report_secured_sectors)
assert_equal([[:archer,11]],w.take_events(0).find { |row| row[1]==:sector_defended }[3])

# Retasking an extracting worker cancels only its work deadline, not combat.
worker=w.instance_variable_get(:@entities).values.find { |u| u.seat==0 && u.kind==:worker }
worker.work_node=[0,0,nil];worker.ready=999;worker.attack_at=999
assert_equal(:ok,r::Seat.new(w,0).order(:move,[worker.id],1))
assert_equal(w.tick,worker.ready)
assert_equal(999,worker.attack_at)

# Last-seen roads retain their observed barrier state, not current hidden state.
w.send(:sight_spell,0,3,200)
wall=w.send(:create,1,:wall,3,exit_to:4)
w.send(:remember_sector,0,3)
w.send(:reposition,own,0)
w.send(:visibility,0,3,-1,:holy_vision)
before=w.survey(0,3)
assert_equal(:remembered,before[:visibility])
assert(before[:exits].any? { |to,_,open| to==4 && !open })
w.send(:kill,wall,cancelled:true)
assert_equal(before[:exits],w.survey(0,3)[:exits],'Hidden destruction leaked through remembered roads')
puts 'Session reports: minute cadence, new counts, final total, interrupted work and last-seen barriers passed.'
