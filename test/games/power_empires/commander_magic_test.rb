# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(12,1,types:[:plain]*12,passages:(0...11).map { |s| [s,s+1] }),
  starts:[0,11],deposits:{0=>[2000,2000],11=>[2000,2000]},workers:4,gold:1000,wood:1000)
%i[keep farm farm farm farm barracks mill forge].each { |k| w.send(:create,0,k,0) }
4.times { w.send(:lent_unit,0,:archer,0) }
seat=r::Seat.new(w,0)
orders=[]
seat.define_singleton_method(:order) do |*args|
  result=super(*args)
  orders<<[summary[:tick],args] if result==:ok
  result
end
bot=r::Commander.new(seat,difficulty: :normal)
enemy=w.send(:lent_unit,1,:necromancer,1);enemy.order=[:hold]
# Keep the target alive long enough to exercise the full technology chain.
w.instance_variable_get(:@owned)[1].values.find { |u| u.kind==:hall }.hp=100000
5000.times { bot.update;w.step }
assert(seat.technologies[:known].include?(:magic_protection),'AI did not complete the real prerequisites and research')
circles=seat.roster.select { |u| u[1]==:rune_circle && !u[4] }
assert_equal(2,circles.size,'Normal AI did not build its protection')
circles.each do |circle|
  occupant=seat.roster.find { |u| u[5]==[:aboard,circle[0]] }
  assert(occupant && r::MagicRules::KEEPERS.include?(occupant[1]),'Circle lacks a legal keeper')
end
assert(orders.any? { |_,args| args[0]==:cast && args[2][0]==:magic_protection },'AI priest never protected the army')
%i[stables temple tower rune_circle].each do |kind|
  assert(orders.any? { |_,args| args[0]==:build && args[2][0]==kind },"AI bypassed construction of #{kind}")
end
assert(orders.any? { |_,args| args[0]==:upgrade && args[2]==:castle },'AI bypassed the castle prerequisite')
puts 'AI magic: paid prerequisite chain, researched priest protection, actual casts and two occupied circles on available sites passed.'
