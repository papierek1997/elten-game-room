# frozen_string_literal: true
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
k=GameRoomPowerEmpires::HostedMatch
config={match_id:'compact-bot-history',layout: :crossroads,seed:42,accounts:%w[Alice Bob bot:AI],bots:{2=>:normal}}
source=k.new(**config,owner:'Alice')
480.times { source.step }
source.seat(0).order(:rally,[1],2)
assert(source.world.summary(2)[:sequence]>0,'The fixture has no computer decisions')
source.hold_for('Bob')
transfer=source.transfer(recipient:'Bob',confirmed_owner:'Bob')
bytes=(0...transfer.parts).map { |i| Base64.strict_decode64(transfer.part(i)['body']) }.join
head,rows=JSON.parse(bytes)
assert_equal(28,head[0])
assert_equal(20,head[4])
assert_equal(1,rows.length,'Bot movement filled the human command journal')
assert_equal(0,rows.first[1])

recover=->(document) do
  text=JSON.generate(document)
  tx=k::Transfer.new(text,Digest::SHA256.hexdigest(text))
  receiver=k::Receiver.new(old_owner:'Alice',viewer:'Bob')
  tx.parts.times { |i| receiver.accept(sender:'Alice',confirmed_owner:'Bob',packet:tx.part(i)) }
  receiver.recover(confirmed_owner:'Bob',**config)
end
assert_raises(k::Invalid) { recover.call([head.take(4)+[80],rows]) }
# Version 23 was written by unreleased builds with other shuttle, surrender
# and planner rules. It is refused at once, not after a long replay.
assert_raises(k::Invalid) { recover.call([[23,*head.drop(1)],rows]) }
assert_raises(k::Invalid) { recover.call([[29,*head.drop(1)],rows]) }
copy=recover.call([head,rows])
until copy.restore_step(budget:16);end
3.times { |seat| assert_equal(source.world.roster(seat),copy.world.roster(seat)) }
# Crossroads has no water. Its original bot decisions are valid for both versions.
# The same holds for the order rules of version 28 and strategy 15.
latest=recover.call([[27,*head.drop(1)],rows])
until latest.restore_step(budget:16);end
assert(latest.world.legacy_order_rules? && !copy.world.legacy_order_rules?)
prior=recover.call([[26,*head.drop(1)],rows])
until prior.restore_step(budget:16);end
assert(prior.world.instance_variable_get(:@legacy_landings))
assert(!copy.world.instance_variable_get(:@legacy_landings))
previous=recover.call([[24,*head.drop(1)],rows])
until previous.restore_step(budget:16);end
3.times { |seat| assert_equal(source.world.roster(seat),previous.world.roster(seat)) }
assert_equal(nil,previous.world.instance_variable_get(:@destroyer_sonar))
older=recover.call([[25,*head.drop(1)],rows])
until older.restore_step(budget:16);end
assert_equal(1,older.world.send(:lent_unit,0,:submarine,0).places)
assert_equal(3,copy.world.send(:lent_unit,0,:submarine,0).places)
head[3]='0'*64
tampered=recover.call([head,rows])
assert_raises(k::Invalid) { until tampered.restore_step(budget:16);end }
# Old compact journals must retain their planner, not merely their JSON shape.
[5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22].each do |version|
  legacy=k.new(**config,owner:'Alice')
  legacy.instance_variable_set(:@journal_version,version)
  legacy.world.legacy_order_rules!
  legacy.world.legacy_landings!
  legacy.world.legacy_coastal_rules!
  legacy.world.legacy_submarine_rules!
  legacy.world.legacy_surrender_rules!
  legacy.world.legacy_air_sight! if version<21
  legacy.world.legacy_march! if version<20
  legacy.world.legacy_opening! if version<17
  legacy.world.legacy_survival_rules! if version<16
  legacy.world.legacy_strategy_rules! if version<13
  legacy.world.legacy_repair_resumption! if version<12
  legacy.world.legacy_worker_rules! if version<7
  legacy.world.legacy_gathering_rules! if version<8
  legacy.world.legacy_magic_rules! if version<9
  strategy={5=>1,6=>2,7=>2,8=>2,9=>2,10=>3,11=>4,12=>5,13=>6,14=>7,15=>8,16=>8,17=>8,18=>9,19=>10,20=>10,21=>11,22=>12}.fetch(version)
  legacy.instance_variable_set(:@commanders,{2=>GameRoomPowerEmpires::Commander.new(legacy.seat(2),difficulty: :normal,seed:44,strategy:strategy)})
  1000.times { legacy.step }
  legacy.hold_for('Bob')
  tx=legacy.transfer(recipient:'Bob',confirmed_owner:'Bob')
  document=JSON.parse((0...tx.parts).map { |i| Base64.strict_decode64(tx.part(i)['body']) }.join)
  old_copy=recover.call(document)
  until old_copy.restore_step(budget:32);end
  3.times { |seat| assert_equal(legacy.world.roster(seat),old_copy.world.roster(seat),'Old worker/planner replay diverged') }
end
puts 'Compact handover: bounded human history, regenerated bots and rejected computer-digest mismatch passed.'
