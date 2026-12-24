# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),starts:[0,3],
  deposits:{},workers:1,seed:7,objective:->(*) {nil})
# Keep the distant participant outside the traversed ground for this route case.
w.instance_variable_get(:@owned)[1].values.each { |u| w.send(:kill,u,cancelled:true,silent:true) }
slow=w.send(:lent_unit,0,:catapult,0)
fast=w.send(:lent_unit,0,:rider,0)
bow=w.send(:lent_unit,0,:archer,0)
seat=r::Seat.new(w,0)
assert_equal(:ok,seat.order(:search,[slow.id,fast.id,bow.id]))
max_separation=0
2000.times do
  w.step
  max_separation=[max_separation,[slow.sector,fast.sector,bow.sector].minmax.then { |a,b| b-a }].max
  break unless slow.order
end
assert_equal(nil,slow.order)
assert_equal(3,slow.sector)
assert(max_separation<=1)
assert(w.take_events(0).any? { |e| e[1]==:search_complete })
assert_equal(:ok,seat.order(:repeat_search,[slow.id,fast.id],true))
assert_equal(:ok,seat.order(:search,[slow.id,fast.id]))
4.times { w.step }
seat.order(:stop,[slow.id])
assert_equal(nil,slow.order)
assert_equal(:search,fast.order.first)
puts 'Search: shared route and pace, bounded separation, completion, repetition setting and individual interruption.'
