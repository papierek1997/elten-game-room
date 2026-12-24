require_relative '../../../lib/power_empires/world'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
map=pe::Terrain.new(6,2,types:[:plain]*6+[:sea]*6,passages:(0...5).map { |s| [s,s+1] })
w=pe::World.new(map:map,starts:[0,5],deposits:{})
archer=w.send(:lent_unit,0,:archer,0)
dark=w.send(:lent_unit,0,:dark_archer,0)
mage=w.send(:lent_unit,0,:mage,0)
boat=w.send(:lent_unit,1,:boat,6)
air=w.send(:lent_unit,1,:air_transport,0)
hall=w.instance_variable_get(:@owned)[1].values.find { |u| u.kind==:hall }
assert_equal(0.5,w.send(:hit_damage,archer,hall,2.5))
assert_equal(0.8,w.send(:hit_damage,archer,hall,4.0))
assert_equal(4.4,w.send(:hit_damage,dark,hall,10.0))
w.send(:equip_unit,boat,:hull); w.send(:equip_unit,air,:air_hull)
assert_equal(0,w.send(:hit_damage,archer,boat,4.0))
assert_equal(2.0,w.send(:hit_damage,dark,boat,10.0))
assert(w.send(:hit_damage,archer,air,2.5)>0)
weapons=w.instance_variable_get(:@weapons)
24.times { w.send(:record_incoming,archer,boat,weapons[:archer]) }
assert_equal(0,w.send(:suppression,boat))
48.times { w.send(:record_incoming,dark,boat,weapons[:dark_archer]) }
assert_equal(0.3,w.send(:suppression,boat))
18.times { w.send(:record_incoming,mage,air,weapons[:mage]) }
assert((w.send(:platform_accuracy,air)-0.35).abs<0.00001)
w.instance_variable_set(:@tick,12)
assert_equal(0,w.send(:suppression,boat))
w.send(:share_tech,0,:incendiary)
wall=w.send(:create,1,:wall,5,exit_to:4)
20.times { w.send(:ignite,archer,wall) }
assert(!w.instance_variable_get(:@fires).key?(wall.id))
12.times { w.send(:ignite,archer,hall) }
assert_equal(3,w.instance_variable_get(:@fires)[hall.id][:level])
initial=hall.hp
4.times { w.instance_variable_set(:@tick,w.tick+1); w.send(:advance_fires) }
assert_equal(8.0,initial-hall.hp)
32.times { w.instance_variable_set(:@tick,w.tick+1); w.send(:advance_fires) }
assert(!w.instance_variable_get(:@fires).key?(hall.id))
assert_equal(42.0,initial-hall.hp,'Three complete fire stages must deal 3*(8+4+2) damage')
w.send(:equip_unit,boat,:fireproof)
12.times { w.send(:ignite,archer,boat) }
initial=boat.hp
4.times { w.instance_variable_set(:@tick,w.tick+1); w.send(:advance_fires) }
assert_equal(1.0,initial-boat.hp)
14.times { w.instance_variable_set(:@tick,w.tick+1); w.send(:advance_fires) }
assert(!w.instance_variable_get(:@fires).key?(boat.id))
puts 'Fleet combat: split damage, zero hull damage, aircraft vulnerability, bounded suppression and fire decay passed.'
