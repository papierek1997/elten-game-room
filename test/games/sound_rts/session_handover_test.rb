# frozen_string_literal: true
require_relative '../../../lib/sound_rts/hosted_match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
k=GameRoomRTS::HostedMatch
config={match_id:'compact-bot-history',layout: :crossroads,seed:42,accounts:%w[Alice Bob bot:AI],bots:{2=>:normal}}
source=k.new(**config,owner:'Alice')
480.times { source.step }
source.seat(0).order(:rally,[1],2)
assert(source.world.summary(2)[:sequence]>0,'The fixture has no computer decisions')
source.hold_for('Bob')
transfer=source.transfer(recipient:'Bob',confirmed_owner:'Bob')
bytes=(0...transfer.parts).map { |i| Base64.strict_decode64(transfer.part(i)['body']) }.join
head,rows=JSON.parse(bytes)
assert_equal(8,head[0])
assert_equal(1,rows.length,'Bot movement filled the human command journal')
assert_equal(0,rows.first[1])

recover=->(document) do
  text=JSON.generate(document)
  tx=k::Transfer.new(text,Digest::SHA256.hexdigest(text))
  receiver=k::Receiver.new(old_owner:'Alice',viewer:'Bob')
  tx.parts.times { |i| receiver.accept(sender:'Alice',confirmed_owner:'Bob',packet:tx.part(i)) }
  receiver.recover(confirmed_owner:'Bob',**config)
end
copy=recover.call([head,rows])
until copy.restore_step(budget:16);end
3.times { |seat| assert_equal(source.world.roster(seat),copy.world.roster(seat)) }
head[3]='0'*64
tampered=recover.call([head,rows])
assert_raises(k::Invalid) { until tampered.restore_step(budget:16);end }
# Old compact journals must retain their planner, not merely their JSON shape.
[5,6,7].each do |version|
  legacy=k.new(**config,owner:'Alice')
  legacy.instance_variable_set(:@journal_version,version)
  legacy.world.legacy_worker_rules! if version<7
  legacy.world.legacy_gathering_rules!
  legacy.instance_variable_set(:@commanders,{2=>GameRoomRTS::Commander.new(legacy.seat(2),difficulty: :normal,seed:44,strategy:version==5 ? 1 : 2)})
  1000.times { legacy.step }
  legacy.hold_for('Bob')
  tx=legacy.transfer(recipient:'Bob',confirmed_owner:'Bob')
  document=JSON.parse((0...tx.parts).map { |i| Base64.strict_decode64(tx.part(i)['body']) }.join)
  old_copy=recover.call(document)
  until old_copy.restore_step(budget:32);end
  3.times { |seat| assert_equal(legacy.world.roster(seat),old_copy.world.roster(seat),'Old worker/planner replay diverged') }
end
puts 'Compact handover: bounded human history, regenerated bots and rejected computer-digest mismatch passed.'
