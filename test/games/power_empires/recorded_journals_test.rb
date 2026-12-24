# frozen_string_literal: true
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

# Journals written by the released revisions named below on a map with ships
# and landings. Changing the number of a current journal cannot replace them:
# the digest covers every decision which that revision really made.
hosted=GameRoomPowerEmpires::HostedMatch
[
  ['9fd13002',19,'[[24,["x","jl7",19,["a","b"],null,[[0,"normal"],[1,"normal"]]],2500,"319555d1aaab138bc7e88f1478ad66075c3e7458657229380f0f5118f55a5507",20],[]]',
    [{hall:1,farm:3,worker:14,barracks:1,mill:1,shipyard:1,boat:2,infantry:2,archer:2},
     {hall:1,farm:3,worker:9,barracks:1,infantry:5,mill:1,shipyard:1,boat:2,archer:2}]],
  ['5d6d4f1f',1,'[[27,["x","jl7",1,["a","b"],null,[[0,"normal"],[1,"normal"]]],3000,"8e75246ebdf0e3e1ff88d4f1b46ba709654face17fcf57531a1846e0ffcd5b2d",20],[]]',
    [{hall:1,farm:4,worker:14,barracks:1,mill:1,infantry:6,archer:3,shipyard:1,boat:2,forge:1,destroyer:1},
     {hall:1,farm:5,worker:13,barracks:1,mill:1,infantry:8,archer:5,shipyard:1,boat:1,destroyer:2}]]
].each do |revision,seed,journal,units|
  receiver=hosted::Receiver.new(old_owner:'A',viewer:'B')
  transfer=hosted::Transfer.new(journal,Digest::SHA256.hexdigest(journal))
  transfer.parts.times { |i| receiver.accept(sender:'A',confirmed_owner:'B',packet:transfer.part(i)) }
  copy=receiver.recover(confirmed_owner:'B',match_id:'x',layout:'jl7',accounts:%w[A B],bots:{0=>:normal,1=>:normal})
  nil until copy.restore_step(budget:256)
  assert_equal(units,2.times.map { |seat| copy.world.roster(seat).map { |row| row[1] }.tally },"revision #{revision}, seed #{seed}")
end
puts 'Recorded journals: versions 24 and 27 of a naval battle restore every decision and unit.'
