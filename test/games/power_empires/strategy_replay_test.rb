# frozen_string_literal: true
require_relative '../../../lib/power_empires/mission_journal'
require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
setup=-> do
  w=r::World.new(map:r::Terrain.new(7,1,types:[:plain]*7,passages:(0...6).map { |i| [i,i+1] },sector_width:24),
    starts:[0,3,6],public_seats:1,deposits:{},workers:1,seed:4,objective:->(*) {nil})
  w.instance_variable_get(:@known)[0][:conversion]=true
  priest=w.send(:lent_unit,0,:priest,2); priest.plot=20*101+50; priest.mana=200
  target=w.send(:lent_unit,1,:infantry,2); target.plot=70*101+50; target.order=[:hold]
  [w,r::MissionJournal.new(w,'strategy-test',4),priest,target]
end
projection=->(w) { [w.instance_variable_get(:@entities).values.map { |u| [u.id,u.kind,u.seat,u.sector,u.plot,u.hp,u.order] },
  (0...3).map { |s| w.summary(s) },w.instance_variable_get(:@desertions)] }
w,j,priest,target=setup.call
j.controller.order(:cast,[priest.id],[:conversion,2,:infantry,target.id])
12.times { w.step }
copy,log,*_=setup.call
log.load(JSON.parse(JSON.generate(j.snapshot)))
until log.advance;end
assert_equal(projection.call(w),projection.call(copy),'Partial conversion replay diverged')
20.times { w.step;copy.step }
assert_equal(projection.call(w),projection.call(copy))
[j,log].each { |record| record.controller.order(:search,[target.id]) }
100.times { w.step;copy.step }
assert_equal(projection.call(w),projection.call(copy),'Group search replay diverged')
config={match_id:'strategy-replay',layout: :crossroads,seed:4,accounts:%w[A B C],owner:'A'}
game=r::HostedMatch.new(**config)
w=game.world
assert_equal(:ok,game.seat(0).order(:resign,[]))
250.times { game.step }
game.hold_for('B')
tx=game.transfer(recipient:'B',confirmed_owner:'B')
bytes=(0...tx.parts).map { |i| Base64.strict_decode64(tx.part(i)['body']) }.join
restored=r::HostedMatch.new(**config)
restored.send(:prepare_restore,bytes)
until restored.restore_step;end
copy=restored.world
assert_equal(projection.call(w),projection.call(copy),'Neutral owners or desertion replay diverged')
1000.times { w.step;copy.step }
assert_equal(projection.call(w),projection.call(copy))

guest=r::RemoteSeat.new(Object.new)
guest.instance_variable_set(:@object_rows,[])
abandoned=w.instance_variable_get(:@entities).values.find { |u| w.abandoned?(u) }
w.send(:sight_spell,1,abandoned.sector,100)
view=w.published_objects(1,abandoned.sector)
guest.send(:apply_sector_objects,JSON.parse(JSON.generate(view)))
assert(guest.instance_variable_get(:@object_rows).any? { |row| row[9]==true },'Guest lost abandoned status')
puts 'New journal: partial conversion, search and neutral desertion survive replay; remote objects retain abandonment.'
