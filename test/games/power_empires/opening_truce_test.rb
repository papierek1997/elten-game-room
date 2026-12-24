# frozen_string_literal: true
require_relative '../../../lib/power_empires/battle'
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
names=%w[A B C D]
health=->(world) { world.instance_variable_get(:@entities).transform_values(&:hp) }
# Neutral artillery starts in range on this map. All teams, including the
# non-participant army, must keep every initial hit point until five seconds.
[0.5,1,2,4].each do |speed|
  now=0.0
  battle=r::Battle.skirmish(layout: :pm5,accounts:names,speed:speed,clock:-> {now})
  w=battle.world
  assert_equal((20*speed).to_i,w.opening_ticks)
  initial=health.call(w)
  assert_equal(0,battle.frame)
  79.times do
    now+=1.0/16
    battle.frame
  end
  assert(w.opening_truce?)
  assert_equal(initial,health.call(w))
  assert((0..3).all? { |s| w.take_events(s).none? { |e| %i[attack offensive lost].include?(e[1]) } })
  now+=1.0/16
  battle.frame
  assert_equal(5.0,now)
  assert(!w.opening_truce?)
  assert(health.call(w)!=initial,'No combat at the shared deadline')
  battle.close
end

[2,3,4].each do |n|
  game=r::HostedMatch.new(match_id:'pm5',layout: :pm5,accounts:names.take(n),owner:'A',speed:4,
    seed:1,bots:(1...n).to_h { |i| [i,:hard] })
  w=game.world
  initial=health.call(w)
  79.times { game.step }
  assert(initial.all? { |id,hp| health.call(w)[id]==hp })
  game.step
  assert(initial.any? { |id,hp| health.call(w)[id]!=hp })
end

# Rebuilding the authority in the middle of the truce must not buy another
# five seconds or silently fall back to normal speed.
args={match_id:'truce',layout: :pm5,accounts:names,seed:1,speed:4}
source=r::HostedMatch.new(**args,owner:'A')
initial=health.call(source.world)
53.times { source.step }
source.hold_for('B')
tx=source.transfer(recipient:'B',confirmed_owner:'B')
rx=r::HostedMatch::Receiver.new(old_owner:'A',viewer:'B')
tx.parts.times { |i| rx.accept(sender:'A',confirmed_owner:'B',packet:tx.part(i)) }
copy=rx.recover(**args,confirmed_owner:'B')
until copy.restore_step(budget:8);end
26.times { copy.step }
assert_equal(initial,health.call(copy.world))
copy.step
assert(health.call(copy.world)!=initial)

w=r::World.new(**r::Scenarios.skirmish(:crossroads,2))
seat=r::Seat.new(w,0)
worker=seat.roster.find { |u| u[1]==:worker }.first
assert_equal(:ok,seat.order(:move,[worker],1))
before=seat.owned_point(worker)
w.instance_variable_get(:@known)[0][:conversion]=true
priest=w.send(:lent_unit,0,:priest,2); priest.mana=200
victim=w.send(:lent_unit,1,:infantry,2); victim.order=[:hold]
assert_equal(:cooldown,seat.order(:cast,[priest.id],[:conversion,2,:infantry,victim.id]))
assert_equal(200,w.send(:available_mana,priest))
assert_equal(:cooldown,w.send(:order_deck_cast,[priest],[:storm,2]))
19.times { w.step }
assert(seat.owned_point(worker)!=before || seat.roster.find { |u| u[0]==worker }[2]==1)
assert_equal(1,victim.seat)
w.step
assert_equal(:ok,seat.order(:cast,[priest.id],[:conversion,2,:infantry,victim.id]))
assert(!r::Campaign.open(0,seed:1).world.opening_truce?)
puts 'Five seconds at all four speeds, neutral forces, handover, movement, spell gating and campaign isolation verified.'
