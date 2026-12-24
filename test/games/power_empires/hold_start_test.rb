# frozen_string_literal: true
require_relative '../../../lib/power_empires/project_board'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
m=pe::MapProject.build(name:'Hold',width:5,height:3,players:2)
m.start_here(1,0,true)
m.start_here(2,14,true)
m.cells[12]['army'] << [0,'archer',3,100]
m.data['neutrals']=2
m.cells[11]['army'] << [-1,'infantry',1,100]
m.claim_on_entry(0,0,'hold',5)
m.claim_on_entry(-1,0)
[0.5,1,2,4].each do |speed|
  w=m.preview(speed:speed)
  19.times { w.step }
  assert_equal(4,w.available_claims.find { |row| row[1]==1 }[4])
  w.step
  assert_equal({archer:3},w.unit_acquisitions(0)[:converted])
  assert_equal([[0,2]],w.available_claims)
end
m.cells[0]['army'] << [2,'worker',1,100]
w=m.preview
24.times { w.step }
assert_equal({},w.unit_acquisitions(0)[:converted])
assert_equal(0,w.available_claims.find { |row| row[1]==1 }[4])
puts 'Start occupation, contested hold and co-located entry race passed.'
