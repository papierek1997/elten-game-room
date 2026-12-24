# frozen_string_literal: true
require_relative '../../../lib/power_empires/mission_journal'
require_relative '../../../lib/power_empires/controls'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
setup=-> do
  w=r::World.new(map:r::Terrain.new(5,1,types:[:plain]*5,passages:(0...4).map { |i| [i,i+1] }),starts:[0,4],public_seats:1,deposits:{},workers:1)
  necro=w.send(:lent_unit,0,:necromancer,0)
  w.send(:lent_unit,0,:worker,2)
  10.times { u=w.send(:lent_unit,1,:infantry,2); u.plot=r::Terrain::CENTER; w.send(:kill,u) }
  [w,r::MissionJournal.new(w,'approach-test',47),necro]
end
w,j,necro=setup.call
c=r::Controls.new(j.controller)
c.directory_select([necro.id]); c.goto(2)
order=c.actions.find { |op,arg,_| op==:cast && arg.first==:raise_dead }
assert_equal([:raise_dead,2,r::Terrain::CENTER],order[1])
assert_equal(:ok,c.execute(order))
assert_equal(200,w.send(:available_mana,necro),'Walking must not spend mana')
assert_equal(:cast,necro.order.first)
500.times do
  break unless w.unit_acquisitions(0)[:resurrected].empty?
  w.step
end
assert_equal({zombie:5,skeleton:5},w.unit_acquisitions(0)[:resurrected])
assert_equal(150,w.send(:available_mana,necro),'Cast spends mana once, on arrival')
copy,replay,_=setup.call
replay.load(j.snapshot)
1000.times { break if replay.advance }
assert(!replay.loading?)
assert_equal(w.roster(0),copy.roster(0))
assert_equal(w.unit_acquisitions(0),copy.unit_acquisitions(0))

w,j,necro=setup.call
assert_equal(:ok,j.controller.order(:cast,[necro.id],[:raise_dead,2,r::Terrain::CENTER]))
assert_equal(:ok,j.controller.order(:stop,[necro.id]))
40.times { w.step }
assert_equal(200,w.send(:available_mana,necro))
assert(w.unit_acquisitions(0)[:resurrected].empty?)
puts 'Raise the dead: one targeted command approaches the corpses, casts in range, replays and cancels without spending mana.'
