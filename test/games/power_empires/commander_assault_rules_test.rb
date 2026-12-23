# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
setup=->(level) do
  w=r::World.new(map:r::Terrain.new(12,1,types:[:plain]*12,passages:(0...11).map { |i| [i,i+1] }),
    starts:[0,11],deposits:{0=>[2000,2000],11=>[2000,2000]},workers:4,gold:1000,wood:1000)
  seat=r::Seat.new(w,0)
  [w,seat,r::Commander.new(seat,difficulty:level)]
end
turn=Struct.new(:tick).new(500)

# Losses alone do not end an assault that still outweighs the defence.
_,_,bot=setup.call(:hard)
op={state: :attack,peak:100.0}
bot.send(:abort_lost_assault,op,turn,:land,5,[],80.0,20.0)
assert_equal(:attack,op[:state],'Hard commander abandoned a winning assault after losses')
bot.send(:abort_lost_assault,op,turn,:land,5,[],80.0,90.0)
assert_equal(:retreat,op[:state],'Worn-down assault weaker than the defence kept attacking')
op={state: :attack,peak:100.0}
bot.send(:abort_lost_assault,op,turn,:land,5,[],30.0,40.0)
assert_equal(:retreat,op[:state],'Outmatched assault kept attacking')

# A failed assault survives a change of the operation's region key.
restored=bot.send(:ground_operation,[:land,3],:land,5,nil)
assert_equal(:waiting,restored[:state],'Failed assault forgotten after the region key changed')
assert_equal(30.0,restored[:failed_power])
fresh=bot.send(:ground_operation,[:land,3],:land,6,nil)
assert_equal(:gather,fresh[:state],'A different goal inherited an unrelated failure')

# Damage right after a visible fight in the same sector is not hidden.
w,seat,bot=setup.call(:normal)
bot.instance_variable_set(:@recent_contact,{4=>490})
assert(bot.send(:recent_contact_in?,4),'Damage after a visible fight was treated as hidden')
assert(!bot.send(:recent_contact_in?,5),'A neighbouring army hid an invisible attacker')
assert(!bot.send(:recent_contact_in?,7),'Distant damage was treated as explained')
puts 'Commander assault rules: losses, remembered failures and recent contact.'
