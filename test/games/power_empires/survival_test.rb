# frozen_string_literal: true
require_relative '../../support/assertions'
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../../lib/power_empires/alerts'
include GameRoomTest::Assertions

def js5_survival
  GameRoomPowerEmpires::HostedMatch.new(match_id:'survival',layout:'js5',seed:2143,
    accounts:%w[A B C],owner:'A',bots:{}).world
end

def remove_workers(w,seat=0,gold=1)
  units=w.instance_variable_get(:@owned).fetch(seat).values
  units.select { |u| u.kind==:worker }.each { |u| w.send(:kill,u,cancelled:true) }
  bank=w.instance_variable_get(:@economies).fetch(seat)
  bank.spend(bank.gold-gold,0)
  w.take_events(seat)
  units.find { |u| u.kind==:hall }
end

w=js5_survival
hall=remove_workers(w)
archer=w.send(:lent_unit,0,:archer,hall.sector)
guards=3.times.map { w.send(:create,0,:guard,hall.sector) }
w.step
rows=w.take_events(0)
assert_equal([:army_only],rows.map { |r| r[1] }.grep(:army_only))
a=GameRoomPowerEmpires::Alerts.new
assert_equal(:army_only,a.ingest(rows,tick:w.tick)[1])
w.step
assert(!w.take_events(0).any? { |r| r[1]==:army_only },'Repeated warning')
w.send(:kill,archer,cancelled:true)
w.step
assert_equal([:defences_only],w.take_events(0).map { |r| r[1] }.grep(:defences_only))
w.instance_variable_get(:@owned).first.values.reject { |u| guards.include?(u) }.each { |u| w.send(:kill,u,cancelled:true) }
w.step
assert(!w.summary(0)[:eliminated],'Armed towers alone still defend')
guards.each { |u| w.send(:kill,u,cancelled:true) }
w.step
assert_equal([[w.tick,:defeat,0,:no_recovery,1]],w.take_events(0).select { |r| r[1]==:defeat })
assert_equal([:eliminated,nil,nil],w.participant_fates)
assert(w.summary(0)[:no_recovery] && !w.outcome,'Allies or opponents can continue')
remove_workers(w,1)
w.step
assert_equal(2,w.outcome)
assert_equal([0,1],w.economic_defeats)
assert_equal([],w.victory_surrenders)

w=js5_survival
hall=remove_workers(w,0,4)
w.step
assert_equal([],w.economic_defeats)
seat=GameRoomPowerEmpires::Seat.new(w,0)
assert_equal(:ok,seat.order(:train,[hall.id],:worker))
w.step
assert(!w.summary(0)[:eliminated],'Paid worker must finish')
assert(!w.take_events(0).any? { |r| %i[army_only defences_only defeat].include?(r[1]) },'Recoverable position')

w=js5_survival
hall=remove_workers(w)
w.send(:create,0,:guard,hall.sector,unfinished:true)
w.step
assert(!w.summary(0)[:eliminated],'A cancelled foundation can pay for a worker')

w=js5_survival
w.instance_variable_get(:@owned).first.values.select { |u| GameRoomPowerEmpires::World::BUILDINGS.key?(u.kind) }.each { |u| w.send(:kill,u,cancelled:true) }
w.step
assert(w.summary(0)[:eliminated],'An isolated army cannot replace a lost settlement')
assert_equal([],w.economic_defeats,'Settlement loss is a separate map objective')

w=js5_survival
3.times { |seat_index| remove_workers(w,seat_index) }
w.step
assert_equal(:draw,w.outcome)
assert_equal([0,1,2],w.economic_defeats)
3.times do |index|
  assert_equal([:defeat],w.take_events(index).map { |r| r[1] }.select { |k| %i[army_only defences_only defeat].include?(k) })
end
puts 'Skirmish recovery, field army, defences and simultaneous losses passed.'
