# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires

%i[easy normal hard].each do |level|
  w=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),
    starts:[0,3],deposits:{},workers:1,seed:1,objective:->(*) {nil})
  own=r::Seat.new(w,0)
  foot=w.send(:lent_unit,0,:infantry,0)
  heavy=w.send(:lent_unit,0,:catapult,0)
  ship=w.send(:lent_unit,0,:air_transport,0)
  bot=r::Commander.new(own,difficulty:level)
  deadline={easy:1920,normal:1440,hard:960}.fetch(level)
  army=own.roster.select { |u| [foot.id,heavy.id].include?(u[0]) }
  turn=r::Commander.const_get(:Turn).new(tick:deadline-1,home:0)
  ready=bot.send(:opening_expedition,turn,army)
  assert_equal([foot.id],ready.map(&:first),'Ordinary infantry should still be able to march')
  assert_equal([:hold],heavy.order,'Heavy unit left the defensive reserve early')
  carriers=own.roster.select { |u| u[0]==ship.id }
  assert_equal({},bot.send(:airlift,carriers,own.roster,army,0,{0=>0},deadline-1))
  assert(army.all? { |u| !%i[embark aboard].include?(own.roster.find { |v| v[0]==u[0] }[5]&.first) })
  turn.tick=deadline
  assert_equal(army,bot.send(:opening_expedition,turn,army),'Heavy unit was held after its deadline')
  assert(!bot.send(:advanced_opening?,deadline))
  old=r::Commander.new(own,difficulty:level,strategy:6)
  assert(!old.send(:advanced_opening?,0),'Existing journal rules changed')

  # Reserve troops can defend: hold does not suppress their own weapons.
  intruder=w.send(:lent_unit,1,:infantry,0)
  intruder.plot=heavy.plot;intruder.hp=1000;intruder.order=[:hold]
  32.times { w.step }
  assert(intruder.hp<1000,'Opening restraint disabled local defence')
end
puts 'Advanced offensives: 8/6/4 game minutes, ordinary raids remain possible, no early airlift, reserves defend.'
