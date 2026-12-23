# frozen_string_literal: true
require_relative '../../../lib/power_empires/world'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
pe=GameRoomPowerEmpires
map=pe::Terrain.new(9,3,types:[:plain]*27,passages:[])
w=pe::World.new(map:map,starts:[0,26],deposits:{},seed:92)
air=w.send(:lent_unit,0,:air_transport,13)
mage=w.send(:lent_unit,0,:mage,13)
w.send(:board_rider,air,mage); w.send(:equip_unit,air,:air_positions)
w.send(:share_tech,0,:storm)
rule=pe::Development::MAGIC[:storm]
hits=failures=0
2000.times do
  mage.mana=200; mage.mana_tick=w.tick
  result=w.send(:transport_spell_attempt,mage,air,:storm,13,pe::Terrain::CENTER,rule)
  assert_equal(200-rule[2],mage.mana)
  if !result
    failures+=1
  elsif result==[13,pe::Terrain::CENTER]
    hits+=1
  else
    s,p=result; x,y=p.divmod(101)
    dx=(s%9-4)*100+x-50;dy=(s/9-1)*100+y-50
    metres=Math.sqrt(dx*dx+dy*dy)*0.12
    assert(metres.between?(5.8,12.2),'Spell scattered outside the agreed radius')
  end
end
assert(failures.between?(340,460),'Cast failure is not approximately 20 percent')
assert(hits.between?(720,880),'Two-stage air cast is not approximately 40 percent exact hits')

# Switching a mixed crew manually must persist even with the mage in slot one.
archers=2.times.map { w.send(:lent_unit,0,:archer,13) }
archers.each { |u| w.send(:board_rider,air,u) }
w.send(:set_deck_mode,[air],:archers)
w.send(:set_deck_mode,[air],:mixed)
third=w.send(:lent_unit,0,:necromancer,13); w.send(:board_rider,air,third)
assert_equal(:ok,w.send(:assign_deck_position,[air],[0,third.id]))
24.times { w.send(:refresh_deck,air) }
assert_equal(third.id,w.fleet_status(0,air.id)[:slots][0][0])
assert(archers.map(&:id).include?(w.fleet_status(0,air.id)[:slots][1][0]))

# A severe fire interrupts the vehicle without discarding its task. The
# ordinary crew cannot shoot while panicking; control returns as fire fades.
enemy=w.send(:lent_unit,1,:archer,13); enemy.plot=pe::Terrain.point(40,0)
w.send(:share_tech,1,:incendiary)
12.times { w.send(:ignite,enemy,air) }
before=air.hp
w.send(:advance_fires)
assert(air.hp<before)
assert(w.instance_variable_get(:@panic).key?(air.id))
assert(!w.send(:passenger_can_fire?,third,air))
12.times { w.instance_variable_set(:@tick,w.tick+1);w.send(:advance_fires);w.send(:advance_panics) }
assert(!w.instance_variable_get(:@panic).key?(air.id))

# Defensive spell approach waits for a known reduction, not a timer, and
# keeps the original task. Only the ship's visible contacts affect this.
attackers=2.times.map { w.send(:lent_unit,1,:mage,13) }
air.stance=:defensive
air.order=[:deck_cast,:storm,14,pe::Terrain::CENTER]
task=air.order.dup
assert(w.send(:defensive_cast_retreat,air),'Threat did not trigger a defensive retreat')
retreat=w.instance_variable_get(:@cast_retreat).fetch(air.id)
w.send(:reposition,air,retreat.first)
assert(w.send(:defensive_cast_retreat,air),'Unchanged threat was retried immediately')
attackers.each { |u| w.send(:kill,u) }
w.send(:kill,enemy)
assert_equal(false,w.send(:defensive_cast_retreat,air))
assert_equal(task,air.order,'Retreat discarded the original spell task')

# Equipment cannot be applied twice for free health, and capture cannot pay
# a cancelled retrofit's resources into the captor's balance.
w.send(:equip_unit,air,:air_hull); air.hp-=8
hp=air.hp;w.send(:equip_unit,air,:air_hull)
assert_equal(hp,air.hp)
w.instance_variable_get(:@refits)[air.id]={tech: :air_fireproof,remaining:20,total:40,cost:[3,5],paid:true}
balance=w.summary(1).values_at(:gold,:wood)
w.send(:convert_entity,air,1)
assert_equal(balance,w.summary(1).values_at(:gold,:wood))
assert(!w.instance_variable_get(:@refits).key?(air.id))
assert_equal(1,mage.seat)
puts 'Fleet state: cast probabilities, scatter bounds, persistent manual crew, fire panic and capture economy passed.'
