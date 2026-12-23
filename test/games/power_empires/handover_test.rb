require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
K=GameRoomPowerEmpires::HostedMatch
opts={match_id:'private-table-round-one',layout: :crossroads,seed:42,accounts:%w[Alice Bob]}
a=K.new(**opts,owner:'Alice')
assert_equal(:ok,a.seat(0).order(:train,[1],:worker))
assert_equal(:ok,a.seat(1).order(:work,[6],[224,1]))
assert_equal(:selection,a.seat(1).order(:stop,[1]))
80.times do |i|
  a.step
  a.seat(0).order(:rally,[1],i) if i%4==0
end
assert_raises(K::Invalid) { a.hold_for('Spectator') }
a.hold_for('Bob')
assert_equal(:paused,a.seat(0).order(:stop_training,[1]))
assert_raises(K::Invalid) {a.transfer(recipient:'Bob',confirmed_owner:'Alice')}
assert_raises(K::Invalid) {a.transfer(recipient:'Spectator',confirmed_owner:'Bob')}
tx=a.transfer(recipient:'Bob',confirmed_owner:'Bob')
# Ownership moved on before Bob's receipt: the same battle is offered again,
# or resumed by its host. A superseded successor cannot retire it.
assert_raises(K::Invalid) {a.reclaim(confirmed_owner:'Bob')}
assert(a.reclaim(confirmed_owner:'Alice').equal?(a) && a.mode==:running)
a.hold_for('Carol',confirmed_owner:'Carol')
a.transfer(recipient:'Carol',confirmed_owner:'Carol')
a.hold_for('Bob',confirmed_owner:'Bob')
assert_raises(K::Invalid) {a.acknowledge(sender:'Carol',digest:tx.digest,confirmed_owner:'Carol')}
tx=a.transfer(recipient:'Bob',confirmed_owner:'Bob')
assert(tx.parts>1)
bad=K::Receiver.new(old_owner:'Alice',viewer:'Bob')
assert_raises(K::Invalid) { bad.accept(sender:'Third',confirmed_owner:'Bob',packet:tx.part(0)) }
assert_raises(K::Invalid) { bad.accept(sender:'Alice',confirmed_owner:'Alice',packet:tx.part(0)) }
assert_equal(:gap,bad.accept(sender:'Alice',confirmed_owner:'Bob',packet:tx.part(1)))
tx.parts.times do |i|
  result=bad.accept(sender:'ALIce',confirmed_owner:'Bob',packet:tx.part(i))
  assert_equal(i==tx.parts-1 ? :complete : :more,result)
  assert_equal(:duplicate,bad.accept(sender:'Alice',confirmed_owner:'Bob',packet:tx.part(i)))
end
assert_raises(K::Invalid) { bad.recover(**opts.merge(match_id:'next-round'),confirmed_owner:'Bob') }
# The successor cannot derive the private board seed; the journal carries it.
b=bad.recover(**opts.merge(seed:7),confirmed_owner:'Bob')
assert_equal(:paused,b.seat(1).order(:train,[5],:worker))
assert_equal(false,b.restore_step(budget:1))
steps=0
until b.restore_step(budget:5);steps+=1;raise if steps>100;end
2.times do |i|
  assert_equal(a.world.summary(i),b.world.summary(i))
  assert_equal(a.world.roster(i),b.world.roster(i))
  assert_equal(a.world.factory(i,i==0 ? 1 : 5),b.world.factory(i,i==0 ? 1 : 5))
end
assert_equal([2,'selection'],b.receive('Bob',{'cmd'=>'stop','ids'=>[6],'n'=>2,'target'=>nil}))
assert_equal(:ok,b.seat(1).order(:train,[5],:worker))
assert_raises(K::Invalid) { a.acknowledge(sender:'Bob',digest:'wrong',confirmed_owner:'Bob') }
a.acknowledge(sender:'Bob',digest:tx.digest,confirmed_owner:'Bob')
assert_equal(:retired,a.mode)
a.step
assert_equal(80,a.world.tick)
b.step
assert_equal(81,b.world.tick)
assert_equal(:paused,a.seat(0).order(:stop_training,[1]))

# Ordinary hosted bots use the same clock before and after a handoff. Rebuild
# both the army and its planner's memory; looking only at resources on the
# very first restored frame would miss an AI restarting its scouting.
bcfg=opts.merge(accounts:%w[Alice Bob bot:AI],bots:{2=>:normal})
reference=K.new(**bcfg,owner:'Alice')
source=K.new(**bcfg,owner:'Alice')
320.times do |i|
  [source,reference].each do |host|
    host.seat(0).order(:work,[2],[0,0]) if i==12
    host.step
  end
end
source.hold_for('Bob')
pack=source.transfer(recipient:'Bob',confirmed_owner:'Bob')
rec=K::Receiver.new(old_owner:'Alice',viewer:'Bob')
pack.parts.times { |i| rec.accept(sender:'Alice',confirmed_owner:'Bob',packet:pack.part(i)) }
migrated=rec.recover(confirmed_owner:'Bob',**bcfg)
until migrated.restore_step(budget:13);end
240.times { reference.step;migrated.step }
3.times do |s|
  assert_equal(reference.world.summary(s),migrated.world.summary(s))
  assert_equal(reference.world.roster(s),migrated.world.roster(s))
end
assert_equal(reference.instance_variable_get(:@history),migrated.instance_variable_get(:@history))
puts 'Power Empires: confirmed private handover, bounded replay, fog/economy, late orders and single authority passed.'
