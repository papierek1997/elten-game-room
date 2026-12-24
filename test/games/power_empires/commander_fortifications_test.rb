# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

def defence_fixture(looped:false)
  r=GameRoomPowerEmpires
  paths=[[0,1],[1,2],[2,5],[5,4],[4,3]]
  paths<<[3,0] if looped
  w=r::World.new(map:r::Terrain.new(3,2,types:[:plain]*6,passages:paths),
    starts:[0,5],deposits:{0=>[2000,2000],5=>[2000,2000]},workers:3,gold:100,wood:100)
  %i[keep farm farm farm barracks mill forge].each { |k| w.send(:create,0,k,0) }
  [w,r::Seat.new(w,0)]
end

# Real boarding, travel and garrison occupancy, not just emitted orders.
%i[easy normal hard].each do |level|
  w,seat=defence_fixture
  gate=w.send(:create,0,:gate,0,exit_to:1)
  tower=w.send(:create,0,:watchpost,0)
  16.times { w.send(:lent_unit,0,:archer,0) }
  bot=GameRoomPowerEmpires::Commander.new(seat,difficulty:level)
  400.times { bot.update;w.step }
  occupied=seat.roster.select { |u| u[5]&.first==:aboard }.group_by { |u| u[5][1] }
  if level==:hard
    [gate,tower].each { |u| assert_equal(GameRoomPowerEmpires::World::TRANSPORT.fetch(u.kind),occupied.fetch(u.id,[]).size,"#{level}: vacant #{u.kind}") }
    soldier=w.instance_variable_get(:@entities)[occupied.fetch(gate.id).first[0]]
    w.send(:kill,soldier)
    300.times { bot.update;w.step }
    assert_equal(2,seat.roster.count { |u| u[5]==[:aboard,gate.id] },'Lost guard was not replaced')
  else
    assert(occupied.empty?,"#{level} assigned a garrison")
  end
end

# An upgrade may close a redundant route, never the only known way out.
[false,true].each do |looped|
  w,seat=defence_fixture(looped:looped)
  earth=w.send(:create,0,:earthwork,0,exit_to:1)
  # Reveal the alternative road through ordinary own scouts on its sectors.
  [1,2,3,4].each { |s| w.send(:lent_unit,0,:archer,s) }
  w.step
  bot=GameRoomPowerEmpires::Commander.new(seat,difficulty: :normal)
  chart=bot.instance_variable_get(:@chart)
  seat.visible_sectors.each { |s| chart.observe(s,seat.survey(s),w.tick) }
  chart.begin_turn(seat.roster,w.tick)
  turn=GameRoomPowerEmpires::Commander.const_get(:Turn).new(units:seat.roster,tech:seat.technologies,economy:seat.summary)
  assert_equal(looped,bot.send(:upgrade_fortification,turn,[seat.roster.find { |u| u[0]==earth.id }]))
  300.times { w.step }
  assert_equal(looped ? :wall : :earthwork,earth.kind)
  assert(w.map.next_step(0,1,:land,0),'Upgrade sealed the only passage')
end

# New defensive construction is paid and goes through the command reducer.
w,seat=defence_fixture
enemy=w.send(:create,1,:guard,2)
w.send(:lent_unit,0,:archer,1)
w.step
bot=GameRoomPowerEmpires::Commander.new(seat,difficulty: :easy)
chart=bot.instance_variable_get(:@chart)
seat.visible_sectors.each { |s| chart.observe(s,seat.survey(s),w.tick) }
chart.begin_turn(seat.roster,w.tick)
bot.instance_variable_get(:@enemy)[2]=[w.tick,true,false,0,false,1]
turn=GameRoomPowerEmpires::Commander.const_get(:Turn).new(orcs:false,base:seat.roster.find { |u| u[1]==:hall },workers:seat.roster.select { |u| u[1]==:worker },
  tick:960,units:seat.roster,economy:seat.summary,tech:seat.technologies,visible:seat.visible_sectors,island:chart.travelled(:land,0))
bot.send(:plan_fortifications,turn)
plan=bot.instance_variable_get(:@fortification_plan)
assert_equal([:watchpost,0,nil],plan)
cash=seat.summary[:gold]
assert_equal(:ok,seat.order(:build,[turn.workers.first[0]],plan.compact))
assert_equal(cash-GameRoomPowerEmpires::World::BUILDINGS[:watchpost][0],seat.summary[:gold])
600.times { w.step }
assert(seat.roster.any? { |u| u[1]==:watchpost && !u[4] },'Defence never completed')
puts 'AI fortifications: hard fills and replaces guards; easy/normal do not; wall upgrades preserve a known passage; construction is paid.'
