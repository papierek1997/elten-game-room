# frozen_string_literal: true
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
k=r::HostedMatch

# Test the authenticated order path at either quarry start, with an idle
# human opponent. Compare total deliveries with the remaining balance.
%i[easy normal hard].each do |level|
  2.times do |index|
    config={match_id:'stone',layout: :jl4,seed:19,accounts:%w[A B],bots:{index=>level},speed:4}
    host=%w[B A][index]
    match=k.new(**config,owner:host)
    world=match.world
    assert_equal(0,world.summary(index)[:stone])
    240.times { match.step }
    assert(world.summary(index)[:stone]>0,"#{level} failed to deliver stone at start #{index}")
    960.times { match.step }
    gold,wood,stone=world.instance_variable_get(:@scores)[index][5,3]
    assert(gold>0 && wood>0,"#{level} neglected gold or wood")
    kinds=world.roster(index).map { |u| u[1] }
    assert(kinds.include?(:barracks) && kinds.include?(:stone_golem),"#{level} did not develop both production lines")
    assert_equal(r::Training::UNITS.fetch(:stone_golem)[4],stone-world.summary(index)[:stone])
    next unless index==1 && level==:normal
    match.hold_for('C',confirmed_owner:'C')
    tx=match.transfer(recipient:'C',confirmed_owner:'C')
    receiver=k::Receiver.new(old_owner:host,viewer:'C')
    tx.parts.times { |i| receiver.accept(sender:host,confirmed_owner:'C',packet:tx.part(i)) }
    copy=receiver.recover(confirmed_owner:'C',**config)
    until copy.restore_step(budget:64);end
    assert_equal(world.summary(index),copy.world.summary(index))
    assert_equal(world.roster(index),copy.world.roster(index))
  end
end

# The worker must deliver the last load and go back to other work.
[:depleted,:destroyed].each do |event|
  world=r::World.new(**r::Scenarios.skirmish(:jl4,2,seed:19))
  bot=r::Commander.new(r::Seat.new(world,0),difficulty: :hard,seed:19)
  sector=world.roster(0).find { |u| u[1]==:hall }[2]
  if event==:depleted
    node=world.instance_variable_get(:@resource_nodes).fetch(sector).find { |row| row[0]==2 }
    node[1]=world.instance_variable_get(:@stock).fetch(sector)[2]=1
  end
  240.times { bot.update;world.step }
  if event==:destroyed
    tower=world.roster(0).find { |u| u[1]==:tower }
    world.send(:kill,world.instance_variable_get(:@entities).fetch(tower[0]))
  else
    assert_equal(1,world.summary(0)[:stone])
  end
  240.times { bot.update;world.step }
  workers=world.roster(0).select { |u| u[1]==:worker }
  jobs=workers.filter_map { |u| u[5][2] if u[5]&.first==:gather }
  assert(!jobs.include?(2),"Workers kept mining after #{event}")
  assert(jobs.include?(0) && jobs.include?(1),"Missing basic miners after #{event}")
end
puts 'Quarry economy, golem prices, handoff and worker reassignment passed.'
