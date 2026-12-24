require_relative '../../../lib/power_empires/match'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/controls'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
map=pe::Terrain.new(8,1,types:[:plain]*8,passages:(0...7).map { |s| [s,s+1] })
w=pe::World.new(map:map,starts:[0,7],deposits:{},gold:500,wood:500)
match=pe::Match.new(w,%w[A B]); seq=0
order=->(op,ids,target=nil) { match.receive('A',{'cmd'=>op,'ids'=>ids,'target'=>target,'n'=>(seq+=1)}).last }
ship=w.send(:lent_unit,0,:air_transport,0)
archers=3.times.map { w.send(:lent_unit,0,:archer,0) }
mage=w.send(:lent_unit,0,:mage,0); mage.mana=200
necro=w.send(:lent_unit,0,:necromancer,0); necro.mana=200
[archers,mage,necro].flatten.each { |u| w.send(:board_rider,ship,u) }
assert(!w.send(:passenger_can_fire?,archers.first,ship))
w.send(:equip_unit,ship,:air_positions)
w.send(:refresh_deck,ship)
12.times { w.step }
assert_equal(2,archers.count { |u| w.send(:passenger_can_fire?,u,ship) })
assert(!w.send(:passenger_can_fire?,mage,ship))
assert_equal('ok',order.call('deck_mode',[ship.id],'mixed'))
12.times { w.step }
assert_equal(1,archers.count { |u| w.send(:passenger_can_fire?,u,ship) })
assert(w.send(:passenger_can_fire?,mage,ship))
assert_equal('ok',order.call('deck_mode',[ship.id],'archers'))
12.times { w.step }
w.send(:share_tech,0,:storm)
assert_equal('ok',order.call('deck_cast',[ship.id],['storm',1,pe::Terrain::CENTER]))
assert_equal(1,w.instance_variable_get(:@mana_reservations).size)
mana=mage.mana
5.times { w.step }
assert_equal(mana,mage.mana,'Travel/position change spent reserved mana')
assert_equal('ok',order.call('stop',[ship.id]))
assert(w.instance_variable_get(:@mana_reservations).empty?)
assert_equal(mana,mage.mana)
assert_equal('ok',order.call('deck_cast',[ship.id],['storm',1,pe::Terrain::CENTER]))
100.times { w.step; break if w.instance_variable_get(:@deck_casts).empty? }
assert(w.instance_variable_get(:@deck_casts).empty?,'Transport never completed its cast approach')
assert(w.instance_variable_get(:@mana_reservations).empty?)
assert(mage.mana<mana,'Attempt did not spend mana')
assert_equal(:archers,w.fleet_status(0,ship.id)[:mode])
12.times { w.step }
assert(!w.send(:passenger_can_fire?,mage,ship),'Spell changed persistent archer mode')
assert_equal('ok',order.call('deck_mode',[ship.id],'magic'))
12.times { w.step }
assert(w.send(:passenger_can_fire?,mage,ship))
mage.mana=0; mage.mana_tick=w.tick
assert(w.send(:passenger_can_fire?,mage,ship),'Empty mana disabled free regular attacks')
assert_equal('mana',order.call('deck_cast',[ship.id],['storm',1,pe::Terrain::CENTER]))
assert_equal('spell',order.call('deck_cast',[ship.id],['raise_dead',1]))

# One visible group action normalises every vehicle to the announced mode.
second=w.send(:lent_unit,0,:air_transport,0)
w.send(:equip_unit,second,:air_positions)
seat=pe::Seat.new(w,0); controls=pe::Controls.new(seat)
controls.directory_select([second.id,ship.id])
choices=controls.actions.select { |a| a.first==:deck_mode }
assert_equal(1,choices.size)
assert_equal(:default,choices.first[1])
assert_equal(:ok,controls.execute(choices.first))
assert_equal([:default,:default],[ship,second].map { |u| w.fleet_status(0,u.id)[:mode] })
puts 'Deck orders: protected cargo, two slots, modes, delayed replacement, reserved mana, travel/cast/cancel and group switch passed.'
