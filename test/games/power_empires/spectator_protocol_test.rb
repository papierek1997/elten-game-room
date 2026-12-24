# frozen_string_literal: true
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../../lib/power_empires/remote_seat'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
make=-> { r::World.new(map:r::Terrain.new(7,1,types:[:plain]*7,passages:(0...6).map { |s| [s,s+1] }),
  starts:[0,6],deposits:{0=>[100,0],6=>[0,100]}) }
w=make.call
off=r::Match.new(w,%w[A B])
on=r::Match.new(w,%w[A B],spectators:true)
wire=->(v) { JSON.parse(JSON.generate(v)) }
watch=->(name,perspective,sector,generation=0) { wire.call(on.query(name,'watch',[perspective,generation,sector,0])) }
%w[hello sector watch roster units factory technology alerts].each do |op|
  assert_equal({'tick'=>0,'result'=>nil},off.query('Guest',op,[nil,0,6,0]),"Disabled viewer leaked #{op}")
end
assert_equal(true,on.query('Guest','hello')['watch'])
assert_equal(nil,on.query('A','watch',[nil,0,6,0]),'Player bypassed fog through observer endpoint')
assert_equal([nil,'spectator'],on.receive('Guest',{'n'=>1,'cmd'=>'resign','ids'=>[],'target'=>nil}))
assert_equal('unknown',watch.call('Guest',0,6)['visibility'])
assert_equal('visible',watch.call('Guest',1,6)['visibility'])
full=watch.call('Guest',nil,6)
assert_equal('visible',full['visibility'])
assert(full['objects'].any? { |row| row[0]==0 && row[2]==1 },'Full view lost player objects')
assert(!full.key?('economy') && !full.key?('receipt') && full['build'].empty?,'Observer got private control state')
assert(!w.visible?(0,6),'Observation uncovered the map for a player')
[[-1,0,0,0],[2,0,0,0],[nil,-1,0,0],[nil,0,-1,0],[nil,0,0,-1],[nil,0,0,0,20000]].each do |arg|
  assert_equal(nil,on.query('Guest','watch',arg),'Malformed observation was accepted')
end
# Two observers and the participant hear independent streams; player fog still applies.
watch.call('Full',nil,6)
watch.call('PlayerB',1,6)
watch.call('PlayerA',0,6)
w.command(1,1,:work,[6],[6,1]);w.step
assert(watch.call('Full',nil,6)['fx'].any? { |row| row[1]=='harvest_wood' })
assert(watch.call('PlayerB',1,6)['fx'].any? { |row| row[1]=='harvest_wood' })
assert_equal([],watch.call('PlayerA',0,6)['fx'],'Player-perspective audio revealed hidden work')
assert(w.take_activity(1).any? { |row| row[1]==:harvest_wood },'Observer consumed player audio')
assert_equal([],watch.call('Full',nil,6)['fx'],'Observer repeated consumed effects')
100.times { |i| watch.call("bounded-#{i}",nil,6) }
assert(w.instance_variable_get(:@observation_frames).size<=64)

# Real read-only decoder and in-process host observer. No synthetic seat/economy.
now=0.0
lane=r::LocalObservation.new(on,'LateGuest')
seat=r::RemoteSeat.new(lane,clock:->{now})
pump=-> { 12.times { seat.refresh;now+=0.1 } }
pump.call
assert(seat.ready? && seat.spectating? && seat.observer? && seat.number.nil?)
assert_equal([],seat.roster)
assert_equal(%i[outcome tick],seat.summary.keys.sort)
assert_equal(:unavailable,seat.order(:resign,[]))
seat.survey(6);pump.call
assert_equal(:visible,seat.survey(6)[:visibility])
old=wire.call(on.query('LateGuest','watch',[nil,0,6,0]))
seat.set_spectator_perspective(0)
assert_equal(:loading,seat.survey(6)[:visibility])
pump.call
assert_equal(:unknown,seat.survey(6)[:visibility])
assert_equal([],seat.objects(6))
seat.set_spectator_perspective(nil)
seat.send(:apply,:watch,[nil,0,6,0],old)
assert_equal(:loading,seat.survey(6)[:visibility],'A→B→A accepted a response from the first A')
pump.call
assert_equal(:visible,seat.survey(6)[:visibility])
seat.set_spectator_perspective(1);pump.call
assert(seat.objects(6).any? { |row| row[0]==0 && row[2]==1 },'Watched player cannot inspect own soldiers')
assert_equal(false,seat.set_spectator_perspective(2))

# A partial greeting while reconnecting cannot leave a previous watch active.
hello=wire.call(on.query('LateGuest','hello'))
seat.send(:apply,:hello,nil,hello.reject { |key,_| key=='tick' })
assert(!seat.spectating? && !seat.ready?, 'An incomplete greeting retained spectator controls')
seat.send(:apply,:watch,[1,3,6,0],old)
seat.send(:apply,:hello,nil,hello)
assert(seat.spectating? && seat.ready?, 'A complete greeting did not restore observation')

# Observing and audio do not affect authoritative replay or RNG.
cfg={match_id:'observer-handoff',layout: :crossroads,seed:10,accounts:%w[A B],spectators:true}
host=r::HostedMatch.new(**cfg,owner:'A')
host.query('Guest','watch',[nil,0,0,0])
20.times { host.step }
host.hold_for('Ref',confirmed_owner:'Ref')
transfer=host.transfer(recipient:'Ref',confirmed_owner:'Ref')
receiver=r::HostedMatch::Receiver.new(old_owner:'A',viewer:'Ref')
transfer.parts.times { |i| receiver.accept(sender:'A',confirmed_owner:'Ref',packet:transfer.part(i)) }
restored=receiver.recover(**cfg,confirmed_owner:'Ref')
restored.restore_step(budget:64) while restored.mode==:restoring
assert_equal(true,restored.query('Guest','hello')['watch'],'Host migration lost spectator setting')
assert_equal(host.world.summary(0),restored.world.summary(0))
assert_equal(host.world.roster(1),restored.world.roster(1))

# Only a match with one human and actual AI seats grants active full-map view.
multi=r::HostedMatch.new(match_id:'humans',layout: :crossroads,seed:10,accounts:%w[A B],owner:'A',spectators:true)
%w[A B].each do |who|
  assert_equal(false,multi.query(who,'hello')['practice_allowed'])
  assert_equal(nil,multi.query(who,'sector',[0,0,nil,nil,true]),'Active multiplayer user requested full map')
  assert_equal(nil,multi.query(who,'watch',[nil,0,0,0]),'Active user impersonated an observer')
end
assert_equal(false,multi.seat(0).set_practice_view(true),'Local host bypassed multiplayer restriction')
training_cfg={match_id:'bots',layout: :crossroads,seed:10,accounts:['A','bot:B'],owner:'A',bots:{1=>:easy}}
training=r::HostedMatch.new(**training_cfg)
reference=r::HostedMatch.new(**training_cfg)
human=training.seat(0)
far=training.world.roster(1).first[2]
assert(human.practice_allowed?)
assert_equal(true,human.set_practice_view(true))
assert_equal(:visible,human.survey(far)[:visibility])
assert(!training.world.visible?(0,far),'Practice changed authoritative fog')
assert_equal(false,training.seat(1).set_practice_view(true),'Bot gained omniscience')
full=training.query('A','sector',[far,0,nil,nil,true])
assert_equal(:visible,full['visibility'])
assert_equal(true,full['practice_view'])
assert_equal(nil,training.query('bot:B','sector',[far,0,nil,nil,true]))
assert_equal(true,human.set_practice_view(false))
assert_equal(reference.seat(0).survey(far),human.survey(far))
120.times { training.step;reference.step }
2.times do |side|
  assert_equal(reference.world.summary(side),training.world.summary(side),'Practice changed simulation or AI')
  assert_equal(reference.world.roster(side),training.world.roster(side))
end
puts 'Spectators: default privacy, full/player fog, no orders, independent bounded audio, stale perspective and host handoff passed.'
