# frozen_string_literal: true
require_relative '../../../lib/power_empires/mission_journal'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
R=GameRoomPowerEmpires

def repair_fixture(legacy:false,start:true,public_seats:2)
  w=R::World.new(map:R::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),
    starts:[0,3],public_seats:public_seats,deposits:{1=>[10000,0]},workers:1,gold:100,wood:100,objective:->(*) { nil })
  w.legacy_repair_resumption! if legacy
  worker=w.instance_variable_get(:@entities).values.find { |u| u.seat==0 && u.kind==:worker }
  worker.auto_gather=false; worker.plot=R::Terrain::CENTER
  site=w.send(:create,0,:farm,0); site.plot=worker.plot
  site.hp=R::World::BUILDINGS.fetch(:farm)[3]*0.5
  nodes=Array.new(4) { [] }; nodes[1]=[[0,10000,R::Terrain::CENTER]]
  w.instance_variable_set(:@resource_nodes,nodes)
  seat=R::Seat.new(w,0)
  if start
    assert_equal(:ok,seat.order(:work,[worker.id],[1,0,R::Terrain::CENTER]))
    4.times { w.step }
    assert_equal([:repair,site.id],worker.order)
  end
  [w,seat,worker,site]
end

def finish_repair(w,site)
  site.hp=w.send(:maximum_health,site)
  8.times { w.step }
end

# The observed case: work lies outside the depleted home square. Completion
# resumes the exact chosen deposit, even with automatic gathering disabled.
w,s,u,site=repair_fixture
saved=[:gather,1,0,R::Terrain::CENTER]
assert_equal(saved,w.instance_variable_get(:@automatic_repairs)[u.id][3])
finish_repair(w,site)
assert_equal(saved,u.order)
300.times { w.step; break if u.work_node }
assert_equal([1,0,R::Terrain::CENTER],u.work_node)
assert(!w.instance_variable_get(:@automatic_repairs).key?(u.id))

# Emergency retargeting retains the original work, not the interrupted repair.
w,s,u,site=repair_fixture
urgent=w.send(:create,0,:farm,0); urgent.plot=u.plot; urgent.hp=1
8.times { w.step }; assert_equal([:repair,urgent.id],u.order)
site.hp=w.send(:maximum_health,site); finish_repair(w,urgent)
assert_equal(saved,u.order)

# Turning off nearby repairs releases a worker to the same previous job.
w,s,u,site=repair_fixture
assert_equal(:ok,s.order(:auto_repair,[u.id],false))
assert_equal(saved,u.order)
assert(w.instance_variable_get(:@repair_crews).empty?)

# Materials can disappear between assignment and the next repair increment.
w,s,u,site=repair_fixture
bank=w.instance_variable_get(:@economies)[0]
bank.spend(bank.gold,bank.wood)
bank.instance_variable_set(:@change,[0,0,0])
w.send(:repair_unit,u,site.id)
w.send(:repair_unit,u,site.id) if u.order&.first==:repair
assert_equal(saved,u.order)

# Manual replacement, including an explicit repair of the same building,
# wins over saved automation. No delayed callback restores the old gathering.
[:move,:stop,:repair].each do |command|
  w,s,u,site=repair_fixture
  argument={move:2,stop:nil,repair:site.id}.fetch(command)
  assert_equal(:ok,s.order(command,[u.id],argument))
  finish_repair(w,site)
  assert(u.order!=saved,command.to_s)
  assert(!w.instance_variable_get(:@automatic_repairs).key?(u.id))
end

# Missing work or storage must not restart an impossible hauling loop.
[:depleted,:blocked,:depot_lost,:node_gone].each do |condition|
  w,s,u,site=repair_fixture
  case condition
  when :depleted then w.instance_variable_get(:@stock)[1][0]=0
  when :blocked then w.map.barrier(0,1,:wall)
  when :depot_lost then w.send(:kill,w.instance_variable_get(:@depots)[0].values.first)
  when :node_gone then w.instance_variable_get(:@resource_nodes)[1].clear
  end
  finish_repair(w,site)
  assert_equal(nil,u.order,condition.to_s)
end

# Already extracted cargo is retained, delivered once, and never recreated.
w,s,u,site=repair_fixture
u.cargo=[0,1]; w.instance_variable_get(:@stock)[1][0]=0
hall=w.instance_variable_get(:@depots)[0].values.first; hall.plot=u.plot
before=s.summary[:gold]
finish_repair(w,site)
assert_equal(nil,u.cargo)
assert_equal(before+1,s.summary[:gold])

# Ownership and lifetime cleanup discard suspended work with the old owner.
[:kill,:convert].each do |action|
  w,s,u,site=repair_fixture
  action==:kill ? w.send(:kill,u) : w.send(:convert_entity,u,1)
  assert(!w.instance_variable_get(:@automatic_repairs).key?(u.id))
  assert(w.instance_variable_get(:@repair_crews).values.none? { |crew| crew.key?(u.id) })
end

# Published old saves keep their original result instead of diverging.
w,s,u,site=repair_fixture(legacy:true)
finish_repair(w,site)
assert_equal(nil,u.order)

# Campaign saves select the same rules both before and after the interruption.
[8,9].each do |format|
  w,_,u,_=repair_fixture(start:false,public_seats:1)
  log=R::MissionJournal.new(w,'repair-resumption',42)
  log.load(log.snapshot.merge('format'=>format)); log.advance
  assert_equal(:ok,log.controller.order(:work,[u.id],[1,0,R::Terrain::CENTER]))
  600.times { w.step }
  assert_equal(format==9 ? saved : nil,u.order)
  copy,_,v,_=repair_fixture(start:false,public_seats:1)
  restored=R::MissionJournal.new(copy,'repair-resumption',42)
  restored.load(JSON.parse(JSON.generate(log.snapshot)))
  until restored.advance(budget:16);end
  assert_equal(w.roster(0),copy.roster(0))
  assert_equal(w.summary(0),copy.summary(0))
  assert_equal(format,restored.snapshot['format'])
end
puts 'Repair resumption: exact deposit, emergencies, manual overrides, unreachable work, cargo, ownership and legacy behavior passed.'
