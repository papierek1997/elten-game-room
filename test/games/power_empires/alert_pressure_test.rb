# frozen_string_literal: true
require_relative '../../../lib/power_empires/alerts'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

alerts=GameRoomPowerEmpires::Alerts
[[:attack,:ranged,true],[:under_attack,:melee,true],[:army_only,nil],[:defences_only,nil],[:search_blocked,nil]].each do |kind,value,first|
  a=alerts.new
  row=[0,kind,0,value,1]
  row<<true if first
  batch=[row]+20.times.map { |s| [7,:built,s,:farm,1] }
  assert_equal(kind,a.ingest(batch,tick:7)&.[](1))
  assert_equal(21,a.diagnostics[:received])
  assert_equal(1,a.diagnostics[:delayed])
  assert_equal(5,a.diagnostics[:overflow])
  a.select_channel(:alerts)
  assert_equal(kind,a.browse(-1)[1])
  assert_equal(nil,a.ingest([row],tick:8))
end
a=alerts.new
assert_equal(:built,a.ingest([[0,:built,1,:farm,1]],tick:12)[1])
a=alerts.new
assert_equal(nil,a.ingest([[0,:built,1,:farm,1]],tick:13))
assert_equal(1,a.diagnostics[:expired])
a.ingest([[14,:built,1,:farm,1]]*2,tick:14)
assert_equal(1,a.diagnostics[:merged])
a=alerts.new
assert_equal(:defeat,a.ingest([[0,:army_only,0,nil,1],[9,:defeat,0,nil,1]],tick:10)[1])
assert_equal(nil,a.ingest([],tick:50))
puts 'Delayed alarms, pressure, expiry and outcome precedence passed.'
