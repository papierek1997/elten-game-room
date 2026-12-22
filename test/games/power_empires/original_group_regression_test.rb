# frozen_string_literal: true
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/controls'
require_relative '../../../lib/power_empires/match'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
land=r::Terrain.new(8,1,types:[:plain]*8,passages:(0...7).map { |n| [n,n+1] })
w=r::World.new(map:land,starts:[0,7],deposits:{},workers:1,gold:500,wood:500)
# This fixture compares the pinned original's immediate, occupied conversion.
# Current channelled, empty-only conversion has separate behavioral cases.
w.legacy_strategy_rules!
s=r::Seat.new(w,0)
v=r::Controls.new(s)
make=->(kind,where=0,side=0){w.send(r::World::TROOPS.key?(kind) ? :lent_unit : :create,side,kind,where)}
archers=3.times.map { make.call(:archer) }
old=make.call(:archer,0,1)
slow=make.call(:catapult); fast=make.call(:rider)
make.call(:mill); make.call(:tower)
numbers=archers.map { |u| s.unit_number(u.id) }
v.directory_select((archers+[fast,slow]).map(&:id))
eligible=v.actions.find { |op,arg,_| op==:upgrade && arg==:dark_archer }.last.size
w.send(:kill,archers[1])
newcomer=make.call(:archer)
12.times { make.call(:infantry) } # a converted older ID must not break pagination
w.send(:convert_entity,old,0)
after=ceiling=0; actual=[]
loop do
  page=w.roster_window(0,after,ceiling)
  actual.concat(page['rows'].map(&:first))
  break if page['done']
  after,ceiling=actual.last,page['ceiling']
end
assert_equal(s.roster.map(&:first).sort,actual)
assert_equal(nil,w.unit_number(1,old.id))
pace=->(u){w.send(:stride,u)}
before=pace.call(fast)>pace.call(slow)
ids=[fast.id,slow.id]
v.directory_select(ids)
assert_equal(ids,v.group(6,remember:true))
same=pace.call(fast)==pace.call(slow) && pace.call(slow)>0
assert_equal({6=>ids},s.saved_groups)
assert_equal({},w.saved_groups(1))
v.directory_select([fast.id])
v.goto(2)
assert_equal(:ok,v.execute(v.actions.find { |c| c.first==:move }))
assert_equal({6=>[slow.id]},s.saved_groups)
again=pace.call(fast)>pace.call(slow)
spells=%i[raise_dead resurrection summon_dragon vision recall storm].map { |x| r::Development::SELF_SPELLS.include?(x) }
ref={archers:numbers,replacement:s.unit_number(newcomer.id),converted:s.unit_number(old.id),
  eligible:eligible,fast_before:before,same_in_group:same,fast_again:again,self_cast:spells}
# Normalized observations of Unit/UseOrder/Player in the pinned Python engine.
assert_equal({archers:[1,2,3],replacement:2,converted:4,eligible:3,fast_before:true,
  same_in_group:true,fast_again:true,self_cast:[true,true,true,false,false,false]},ref)
casters=[make.call(:necromancer,0),make.call(:necromancer,5)]
casters.each do |u|
  victim=make.call(:infantry,u.sector)
  victim.plot=u.plot=r::Terrain::CENTER
  w.send(:kill,victim)
end
v.directory_select(casters.map(&:id))
v.goto(3)
spell=v.actions.find { |op,arg,_| op==:cast && arg==[:raise_dead,3,r::Terrain::CENTER] }
assert_equal(casters.map(&:id),spell.last)
# The new UI targets a location. Old commands without a location still raise
# nearby bodies for each selected caster, preserving recorded Python behavior.
assert_equal(:ok,s.order(:cast,casters.map(&:id),[:raise_dead]))
assert_equal([0,5],s.roster.filter_map { |row| row[2] if row[1]==:zombie }.sort)
assert_equal(:spell,s.order(:cast,[casters.first.id],[:vision]))
# In Power Empires a priest can convert a building and the occupants belong to
# whoever owns the carrier. A passenger does not see the world from below deck.
w.instance_variable_get(:@known)[0][:conversion]=true
priest=-> { x=make.call(:priest,2);x.plot=r::Terrain::CENTER;x.mana=200;x }
enemy=r::Seat.new(w,1)
carrier=make.call(:air_transport,2,1); rider=make.call(:infantry,2,1)
carrier.plot=r::Terrain::CENTER
assert_equal(:ok,enemy.order(:load,[carrier.id],rider.id))
500.times { w.step; break if rider.aboard }
assert_equal(carrier.id,rider.aboard,'Passenger did not finish loading before conversion')
caster=priest.call
assert_equal(:ok,s.order(:cast,[caster.id],[:conversion,2,:air_transport,carrier.id]))
assert_equal([0,carrier.id],[rider.seat,rider.aboard])
assert_equal(nil,s.owned_point(rider.id))
assert(!enemy.roster.any? { |row| row.first==rider.id })
assert_equal(:ok,s.order(:unload,[carrier.id],2))
4.times { w.step }
assert(rider.aboard.nil? && s.owned_point(rider.id))
building=make.call(:barracks,2,1);building.plot=r::Terrain::CENTER
# Armies added for the numbering and formation checks still occupy housing.
[0,1].each { |side| 8.times { make.call(:farm,side.zero? ? 0 : 7,side) } }
assert_equal(:ok,enemy.order(:train_once,[building.id],:infantry))
money=enemy.summary.values_at(:gold,:wood)
caster=priest.call
v.directory_select([caster.id]);v.goto(2)
assert(v.actions.any? { |op,args,_| op==:cast && args==[:conversion,2,:barracks] })
wire=r::Match.new(w,%w[A B])
msg={'cmd'=>'cast','ids'=>[caster.id],'n'=>s.summary[:sequence]+1,'target'=>['conversion',2,'barracks',building.id]}
assert_equal('ok',wire.receive('A',msg).last)
assert_equal(0,building.seat)
assert_equal(nil,enemy.factory(building.id))
assert_equal(nil,s.factory(building.id)[:training])
assert_equal(money,enemy.summary.values_at(:gold,:wood),'Conversion cleared the queue without repaying the former owner')
assert_equal(:selection,enemy.order(:train_once,[building.id],:infantry))
assert_equal(:ok,s.order(:train_once,[building.id],:infantry))
site=w.send(:create,1,:farm,2,unfinished:true);site.work=12;site.plot=r::Terrain::CENTER
assert_equal(:ok,s.order(:cast,[priest.call.id],[:conversion,2,:farm,site.id]))
assert_equal([0,true,12],[site.seat,site.unfinished,site.work])
puts JSON.generate(ref)
