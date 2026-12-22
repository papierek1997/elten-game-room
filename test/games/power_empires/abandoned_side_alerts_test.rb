# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires

# The offensive alert table is created at the first combat tick. A side
# abandoned after that tick still needs its own entry, or the first shot
# of its provoked troops stops the whole simulation.
w=r::World.new(map:r::Terrain.new(7,1,types:[:plain]*7,passages:(0...6).map { |i| [i,i+1] },sector_width:24),
  starts:[0,3,6],deposits:{},workers:1,seed:4,objective:->(*) {nil})
w.step
neutral=w.send(:lent_unit,1,:archer,2); neutral.plot=70*101+50
own=w.send(:lent_unit,0,:archer,2); own.plot=60*101+50; own.order=[:hold]
r::Seat.new(w,1).order(:resign,[])
seats=w.instance_variable_get(:@seats)
assert_equal(seats,w.instance_variable_get(:@offensive_alerts).size,'Abandoned side has no offensive alert history')
20.times { w.step }
r::Seat.new(w,0).order(:focus_fire,[own.id],[2,:archer,neutral.id])
40.times { w.step }
assert(own.hp<r::World::TROOPS.fetch(:archer)[0] || neutral.hp<r::World::TROOPS.fetch(:archer)[0],'Provoked abandoned troops did not fight back')
puts 'Abandoned side alerts: a surrender after the first combat tick keeps combat running.'
