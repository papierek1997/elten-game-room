# frozen_string_literal: true
require_relative '../../support/power_empires_player'
require_relative '../../../lib/power_empires/results'
include GameRoomTest::Assertions

class RecordedCampaignPlayer < PowerEmpiresPlayer
  def initialize(mission)
    super(mission.world)
    @seat=mission.journal.controller
  end
end

def restored_mission(mission,index)
  copy=GameRoomPowerEmpires::Campaign.open(index)
  copy.journal.load(mission.journal.snapshot)
  10_000.times { break if copy.journal.advance }
  assert(!copy.journal.loading?,'Mission restoration did not finish')
  assert_equal(mission.world.unit_acquisitions(0),copy.world.unit_acquisitions(0),'Save/replay changed acquisitions')
  copy
end

# Play the actual ocean mission: conversion is neither training nor killing.
m=GameRoomPowerEmpires::Campaign.open(4)
p=RecordedCampaignPlayer.new(m)
priest=p.ids(:priest).first
assert_equal(:route,p.seat.order(:move,[priest],p.square('B1')))
p.until_true { p.seat.survey(p.square('A1')).fetch(:counts).keys.any? { |_,kind| kind==:air_transport } }
p.spell(:conversion,priest,'A1')
p.until_true { !p.ids(:air_transport).empty? }
assert_equal({air_transport:1},m.world.unit_acquisitions(0)[:converted])
restored_mission(m,4)
plane=p.ids(:air_transport).first
p.order(:embark,priest,plane)
p.until_true { p.rows(:priest).first[5]==[:aboard,plane] }
p.go(plane,'D1');p.order(:unload,plane,p.square('D1'));p.ticks(420)
p.spell(:conversion,priest,'E1');p.until_true { !p.ids(:boat).empty? }
ship=p.ids(:boat).first
p.order(:embark,priest,ship)
p.until_true { p.rows(:priest).first[5]==[:aboard,ship] }
p.go(ship,'F1');p.win
assert_equal({air_transport:1,boat:1},m.world.unit_acquisitions(0)[:converted])
assert_equal([0]*8,m.world.summary(0)[:score])
text=GameRoomPowerEmpires::Results.text(m.world.summary(0)[:score],acquisitions:m.world.unit_acquisitions(0))
assert(text.include?('1 air transport') && text.include?('1 transport boat'),'Ocean result omits the acquired transports')
assert(text.include?('Buildings completed: 0'),'Zero statistics disappeared')
assert(text.include?('Resurrected units: 0'),'Zero acquisition categories disappeared')
restored_mission(m,4)
snapshot=m.world.unit_acquisitions(0)
snapshot[:converted].clear
assert_equal(2,m.world.unit_acquisitions(0)[:converted].values.sum,'Readout mutated model counters')

# Resurrect real starting casualties in the fallen-riders lesson.
m=GameRoomPowerEmpires::Campaign.open(3);p=RecordedCampaignPlayer.new(m)
p.ticks(1);assert(p.ids(:rider).empty?)
p.go(p.ids(:priest),'B1')
p.until_true { p.rows(:priest).all? { |row| row[2]==p.square('B1') && row[5].nil? } }
p.ids(:priest).first(3).each { |caster| p.spell(:resurrection,caster,'B1') }
assert_equal({rider:18},m.world.unit_acquisitions(0)[:resurrected])
restored_mission(m,3)

# Necromancy consumes enemy corpses too. Count the resulting types, not the
# spell invocation or the defeated type, and reconstruct them from a save.
m=GameRoomPowerEmpires::Campaign.open(8);p=RecordedCampaignPlayer.new(m)
p.ticks(24)
casters=p.ids(:necromancer)
casters.each { |caster| p.spell(:blight,caster,'B1') }
p.ticks(92)
caster=casters.first
p.order(:position,caster,[p.square('B1'),GameRoomPowerEmpires::Terrain::CENTER])
p.until_true { p.rows(:necromancer).find { |r| r[0]==caster }[5].nil? }
p.spell(:raise_dead,caster,'B1')
assert_equal({zombie:5,skeleton:5},m.world.unit_acquisitions(0)[:resurrected],'Raise the dead omitted necromancer acquisitions')
score=m.world.instance_variable_get(:@scores).fetch(0)
assert_equal(0,score[0],'Necromancy counted as recruitment')
text=GameRoomPowerEmpires::Results.text(score,acquisitions:m.world.unit_acquisitions(0))
assert(text.include?('5 zombies') && text.include?('5 skeletons'),'Result omitted raised unit types')
restored_mission(m,8)

# Focused ownership fixtures also cover a building and carried passengers.
w=GameRoomPowerEmpires::Campaign.open(4).world
transport=w.send(:create,1,:air_transport,0)
passenger=w.send(:create,1,:archer,0)
passenger.aboard=transport.id
w.instance_variable_get(:@passengers)[transport.id]={passenger.id=>true}
building=w.send(:create,1,:farm,0)
w.send(:convert_entity,transport,0)
w.send(:convert_entity,transport,0)
w.send(:convert_entity,building,0)
assert_equal({air_transport:1,archer:1,farm:1},w.unit_acquisitions(0)[:converted])
assert_equal({},w.unit_acquisitions(1)[:converted])
text=GameRoomPowerEmpires::Results.text([0]*8,acquisitions:w.unit_acquisitions(0))
assert(text.include?('Converted buildings: 1'),'Captured building missing from results')
assert(text.include?('1 archer'),'Captured passenger missing from results')
puts 'Campaign acquisitions: real transport conversions and resurrections, zero counters, names, deterministic save/replay, buildings, passengers and no duplicate self-conversion passed.'
