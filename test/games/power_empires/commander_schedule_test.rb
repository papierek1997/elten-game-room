# frozen_string_literal: true
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

pe=GameRoomPowerEmpires
seats=(1..7).to_a
assert_equal({},pe::Commander.planning_slots([2,4],7))
slots=pe::Commander.planning_slots(seats,7)
assert_equal(slots,pe::Commander.planning_slots(seats.reverse,7))
assert_equal(7,7.times.map { |seed| pe::Commander.planning_slots(seats,seed)[1].first }.uniq.size)

config={match_id:'phase',layout:'js11',accounts:%w[A B C D E F G H],seed:7,
  bots:seats.to_h { |i| [i,:hard] }}
source=pe::HostedMatch.new(**config,owner:'A')
planners=->(game){game.instance_variable_get(:@commanders).values}
due=->(game){planners.call(game).map { |bot| bot.instance_variable_get(:@next) }}
assert_equal([0]*7,due.call(source))
source.step
assert_equal([10,11,12,14,15,17,18],due.call(source))
88.times { source.step }
assert_equal([90,91,92,94,95,97,98],due.call(source))
old=pe::Commander.new(source.seat(1),strategy:12,difficulty: :hard,slot:[2,3])
old.update
assert_equal(99,old.instance_variable_get(:@next))
source.hold_for('B')
tx=source.transfer(recipient:'B',confirmed_owner:'B')
rx=pe::HostedMatch::Receiver.new(old_owner:'A',viewer:'B')
tx.parts.times { |i| rx.accept(sender:'A',confirmed_owner:'B',packet:tx.part(i)) }
copy=rx.recover(confirmed_owner:'B',**config)
until copy.restore_step(budget:16);end
assert_equal(due.call(source),due.call(copy))
8.times { |i| assert_equal(source.world.roster(i),copy.world.roster(i)) }
puts 'Opening parity, rotated planner slots, legacy cadence and host handover passed.'
