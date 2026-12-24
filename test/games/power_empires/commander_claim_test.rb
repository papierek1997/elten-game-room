# frozen_string_literal: true
require_relative '../../../lib/power_empires/project_board'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

pe=GameRoomPowerEmpires
m=pe::MapProject.build(name:'Race',width:7,height:5,players:2)
m.start_here(1,0,true)
m.start_here(2,34,true)
m.cells[30]['army'] << [0,'archer',3,100]
m.cells[0]['army'] << [1,'infantry',3,100]
[[nil,nil],['hold',25],['power',150]].each do |mode,value|
  m.claim_on_entry(0,2,mode,value)
  w=m.preview
  bot=pe::Commander.new(pe::Seat.new(w,0),difficulty: :normal,seed:2)
  900.times do
    bot.update
    w.step
    break if w.available_claims.empty?
  end
  assert_equal({archer:3},w.unit_acquisitions(0)[:converted],mode.to_s)
  assert(w.tick>=240)
end
m.claim_on_entry(0,2,'troops_count',1)
w=m.preview
bot=pe::Commander.new(pe::Seat.new(w,0),difficulty: :normal)
bot.update
assert_equal([],bot.instance_variable_get(:@objectives))
puts 'Public claim orders, timed occupation, combat strength and unmet threshold passed.'
