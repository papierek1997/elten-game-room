require_relative '../../../lib/power_empires/terrain'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
t=r::Terrain.new(10,10,types:[:plain]*100,passages:[],layers:Array.new(100) { [7,false,[100,100],[0,0]] })
route=->(from,to,medium) do
  path=[from]
  100.times do
    break if path.last==to
    step=t.next_step(path.last,to,medium)
    break unless step
    path<<step
  end
  path
end
%i[air water].each do |medium|
  assert_equal([99,89,79,69,59,49],route.call(99,49,medium),'Observed same-column zigzag')
  assert_equal([90,91,92,93,94],route.call(90,94,medium),'Observed same-row zigzag')
  assert_equal([99,88,77,66,55,44],route.call(99,44,medium),'Useful diagonals were removed')
  assert_equal(5.0,t.routes_to(49,medium).last[99])
  assert(t.flow(49,medium).equal?(t.flow(49,medium)),'Army lost shared route cache')
end
30.times { |to| t.flow(to,:air) }
assert_equal(r::Terrain::ROUTE_CACHE,t.instance_variable_get(:@routes).size)
# A narrow water obstacle must still be routed around, without crossing land.
layers=Array.new(25) { [7,false,[100,100],[0,0]] }
layers[12]=[5,false,[100,100],[0,0]]
blocked=r::Terrain.new(5,5,types:[:plain]*25,passages:[],layers:layers)
hop=blocked.next_step(11,13,:water)
assert(hop && hop!=12,'Sailing crossed a non-water cell')
assert_equal(nil,blocked.next_step(11,12,:water))
puts 'Route geometry: observed straight paths, useful diagonals, shoreline, shared bounded cache passed.'
