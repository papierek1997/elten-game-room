# frozen_string_literal: true
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
host=r::HostedMatch.new(match_id:'allied-observation',layout: :m1,seed:42,accounts:%w[A B C D],owner:'A',teams:[0,0,1,0])
w=host.world
destroy=->(s) { w.instance_variable_get(:@owned)[s].values.dup.each { |u| w.send(:kill,u) };w.step }
assert_equal(nil,host.query('A','ally_units',[1,0,0]),'Living player obtained an observation roster')
destroy.call(0)
seat=host.seat(0);seat.enable_participant_observation
assert(seat.eliminated?)
assert_equal([1,3],seat.observation_allies)
assert_equal(w.roster(1),seat.roster)
assert_equal(:unavailable,seat.order(:stop,[seat.roster.first[0]]))
assert(!seat.set_observation_target(2),'Enemy perspective authorized army shortcuts')
assert_equal(nil,host.query('A','ally_units',[2,0,0]))
assert(!host.query('Coach','ally_units',[1,0,0]).key?('rows'))
assert(seat.set_observation_target(3))
assert_equal(w.roster(3),seat.roster)
assert_equal([:eliminated,nil,nil,nil],seat.participant_fates)

now=0.0
radio=Object.new
radio.define_singleton_method(:epoch){1}
radio.define_singleton_method(:ready){true}
answers={};counter=0
radio.define_singleton_method(:request) do |type,arg|
  counter+=1;answers[counter]=JSON.parse(JSON.generate(host.query('A',type,arg)));counter
end
radio.define_singleton_method(:answered?){|id|answers.key?(id)}
radio.define_singleton_method(:take){|id|answers.delete(id)}
radio.define_singleton_method(:pending?){|id|answers.key?(id)}
remote=r::RemoteSeat.new(radio,clock:->{now})
pump=-> { 80.times { remote.refresh;now+=0.1 } }
pump.call
assert_equal(1,remote.observation_target)
assert_equal(w.roster(1),remote.roster)
assert(remote.roster_complete?)
assert_equal(:unavailable,remote.order(:stop,[remote.roster.first[0]]))
assert(remote.set_observation_target(3));pump.call
assert_equal(w.roster(3),remote.roster)
stale=host.query('A','ally_units',[3,0,0])
destroy.call(3);pump.call
assert_equal(1,remote.observation_target)
remote.send(:apply,:ally_units,[3,0,0],JSON.parse(JSON.generate(stale)))
assert_equal(w.roster(1),remote.roster,'Late page restored a former observation target')
destroy.call(1);pump.call
assert_equal([],remote.roster)
assert_equal([],remote.observation_allies)
assert_equal(nil,remote.observation_target)
assert_equal([],seat.roster)
remote.send(:apply,:units,[0,0],JSON.parse(JSON.generate(stale)))
assert_equal([],remote.roster,'An old own-army page repopulated a defeated seat')
puts 'Participant observation: living ally only, no commands, authenticated queries, paging, target change, late reply and last ally loss passed.'
