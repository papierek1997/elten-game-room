# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires

def magic_world
  r=GameRoomPowerEmpires
  r::World.new(map:r::Terrain.new(8,1,types:[:plain]*8,passages:(0...7).map { |i| [i,i+1] }),
    starts:[0,7],deposits:{},gold:500,wood:500,workers:1)
end

w=magic_world
seat=r::Seat.new(w,0)
caster=w.send(:lent_unit,0,:priest,0)
victim=w.send(:lent_unit,0,:infantry,0)
attacker=w.send(:lent_unit,1,:mage,7)
dark=w.send(:lent_unit,1,:dark_archer,7)
archer=w.send(:lent_unit,1,:archer,7)
assert(!w.spell_available?(0,:magic_protection))
w.send(:share_tech,0,:magic_protection)
assert_equal(:ok,seat.order(:cast,[caster.id],[:magic_protection,0]))
assert_equal(100,w.send(:available_mana,caster))
assert_equal(50,w.send(:magic_protection,victim))
assert_equal(3.75,w.send(:hit_damage,attacker,victim,8.0)) # Infantry has 0.5 armor.
assert_equal(8.0,w.send(:hit_damage,dark,victim,10.0))
assert_equal(2.0,w.send(:hit_damage,archer,victim,2.5),'Physical arrows must not be reduced')
w.send(:reposition,victim,2)
assert_equal(50,w.send(:magic_protection,victim),'Personal protection follows the unit')
80.times { w.step }
assert_equal(0,w.send(:magic_protection,victim),'Protection must expire after 20 seconds')

w=magic_world; seat=r::Seat.new(w,0)
victim=w.send(:lent_unit,0,:infantry,0)
circles=5.times.map { w.send(:create,0,:rune_circle,0) }
keepers=5.times.map { w.send(:lent_unit,0,:mage,0) }
circles.zip(keepers).each_with_index do |(circle,keeper),i|
  circle.plot=victim.plot
  w.send(:board_rider,circle,keeper)
  assert_equal([25,45,57,65,65][i],w.send(:magic_protection,victim))
  assert_equal(0,w.send(:room_in,circle),'One mage occupies the only post')
  assert(!w.send(:passenger_can_fire?,keeper,circle))
end
assert_equal(65,w.send(:magic_protection,circles.first),'A circle protects itself')
assert_equal(nil,w.send(:fire_profile,circles.first))
w.send(:cast_magic_protection,0,0,victim.plot,w.send(:metres,6))
assert_equal(65,w.send(:magic_protection,victim),'The spell and buildings must not add their percentages')
3.times do |i|
  assert_equal(:ok,seat.order(:unload,[circles[i].id],0))
  assert_equal(0,w.send(:available_mana,keepers[i]))
end
assert_equal(50,w.send(:magic_protection,victim),'Two circles lose to the stronger personal spell')
old=circles.last.seat
w.send(:convert_entity,circles.last,1)
assert_equal(old,circles.last.seat,'A runic circle cannot be converted')
w.send(:kill,circles.last)
assert_equal(0,w.send(:available_mana,keepers.last),'A keeper escaping a destroyed circle also loses mana')

w=magic_world; seat=r::Seat.new(w,0)
circle=w.send(:create,0,:rune_circle,0)
infantry=w.send(:lent_unit,0,:infantry,0)
mage=w.send(:lent_unit,0,:mage,0)
priest=w.send(:lent_unit,0,:priest,0)
mage.plot=priest.plot=circle.plot
assert_equal(:passengers,seat.order(:load,[circle.id],infantry.id))
assert_equal(:ok,seat.order(:embark,[mage.id,priest.id],circle.id))
4.times { w.step }
cargo=w.instance_variable_get(:@passengers).fetch(circle.id)
assert_equal(1,cargo.size,'Group boarding cannot bypass the single post')
assert_equal(1,cargo.values.sum)

w=magic_world; seat=r::Seat.new(w,0)
w.send(:create,0,:temple,0)
worker=w.instance_variable_get(:@owned)[0].values.find { |u| u.kind==:worker }
assert_equal(:rune_keeper,seat.order(:build,[worker.id],[:rune_circle,0]))
mage=w.send(:lent_unit,0,:mage,0)
assert_equal(:ok,seat.order(:build,[worker.id],[:rune_circle,0]))
site=w.instance_variable_get(:@owned)[0].values.find { |u| u.kind==:rune_circle }
worker.plot=site.plot
16.times { w.step }
assert(site.work.positive?)
progress=site.work; stock=seat.summary.values_at(:gold,:wood)
w.send(:reposition,mage,1)
16.times { w.step }
assert_equal(progress,site.work,'Construction continued without its keeper')
assert_equal(stock,seat.summary.values_at(:gold,:wood))
w.send(:reposition,mage,0)
16.times { w.step }
assert(site.work>progress,'Construction failed to resume')

# Area spells respect allied circles, while physical fire remains independent.
w=r::World.new(map:r::Terrain.new(8,1,types:[:plain]*8,passages:(0...7).map { |i| [i,i+1] }),
  starts:[0,6,7],teams:[0,0,1],deposits:{},workers:1)
circle=w.send(:create,0,:rune_circle,0)
keeper=w.send(:lent_unit,0,:priest,0)
w.send(:board_rider,circle,keeper)
friend=w.send(:lent_unit,1,:infantry,0)
enemy=w.send(:lent_unit,2,:infantry,0)
farm=w.send(:create,1,:farm,0)
[friend,enemy,farm].each { |u| u.plot=circle.plot }
assert_equal(25,w.send(:magic_protection,friend))
assert_equal(0,w.send(:magic_protection,enemy))
w.send(:reposition,friend,4)
assert_equal(0,w.send(:magic_protection,friend),'Moving outside the aura must invalidate a same-tick result')
w.send(:reposition,friend,0); friend.plot=circle.plot
w.instance_variable_get(:@spell_fields)<<[0,:storm,8,circle.plot,2]
w.instance_variable_set(:@tick,4)
before=[friend.hp,enemy.hp,farm.hp]
damage=w.instance_variable_get(:@field_damage).fetch(:storm)
w.send(:advance_magic)
assert_equal([damage*0.75,damage,damage*0.75].map { |n| n.round(6) },before.zip([friend.hp,enemy.hp,farm.hp]).map { |a,b| (a-b).round(6) })
archer=w.send(:lent_unit,2,:archer,7)
w.send(:share_tech,2,:incendiary)
3.times { w.send(:ignite,archer,farm) }
hp=farm.hp; w.send(:advance_fires)
assert_equal(0.5,hp-farm.hp,'Magic protection must not reduce incendiary fire')
assert_equal(:selection,r::Seat.new(w,0).order(:cast,[keeper.id],[:vision,0]),'A circle keeper cannot cast')

# A distant, paid plan waits too: no foundation may appear without supervision.
w=magic_world; seat=r::Seat.new(w,0)
w.send(:create,0,:temple,0)
worker=w.instance_variable_get(:@owned)[0].values.find { |u| u.kind==:worker }
mage=w.send(:lent_unit,0,:mage,1)
before=seat.summary.values_at(:gold,:wood)
assert_equal(:ok,seat.order(:build,[worker.id],[:rune_circle,1]))
reserved=seat.summary.values_at(:gold,:wood)
assert_equal([30,10],before.zip(reserved).map { |a,b| a-b })
w.send(:reposition,mage,2)
300.times { w.step }
assert_equal(1,worker.sector)
assert(!w.instance_variable_get(:@owned)[0].values.any? { |u| u.kind==:rune_circle })
assert_equal(reserved,seat.summary.values_at(:gold,:wood))
w.send(:reposition,mage,1)
300.times { w.step; break if w.instance_variable_get(:@owned)[0].values.any? { |u| u.kind==:rune_circle && u.work.positive? } }
assert(w.instance_variable_get(:@owned)[0].values.any? { |u| u.kind==:rune_circle && u.work.positive? })
puts 'Magic protection: damage channels, allies, fields, expiry, overlap, garrison restrictions, exit mana and supervised construction passed.'
