# frozen_string_literal: true
require_relative '../../../lib/sound_rts/hosted_match'
require_relative '../../../lib/sound_rts/radio'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
rts=GameRoomRTS
land=rts::Terrain.new(9,1,types:[:plain]*9,passages:(0...8).map { |i| [i,i+1] })
w=rts::World.new(map:land,starts:[0,2,8],teams:[0,0,1],deposits:{2=>[500,500]},gold:100,wood:100,workers:1)
a,b,c=3.times.map { |n| rts::Seat.new(w,n) }
assert_equal([5,5,180,8],rts::World::BUILDINGS.fetch(:farm).values_at(0,1,2,4))
peon=w.instance_variable_get(:@entities).fetch(a.roster.find { |r| r[1]==:worker }.first)
assert_equal(:ok,a.order(:auto_gather,[peon.id],false))
assert_equal(:ok,b.order(:auto_gather,[b.roster.last.first],false))
assert_equal(:ok,a.order(:work,[peon.id],[2,0]))
square_before=peon.sector; position_before=peon.plot
w.step
assert_equal(square_before,peon.sector,'A worker crossed a sector in one step')
assert(position_before!=peon.plot,'The worker did not set off')
220.times { w.step; break if a.summary[:gold]>100 }
assert_equal([101,100],[a.summary[:gold],b.summary[:gold]],'The delivery must credit the worker, not the allied store')
assert_equal(2,w.send(:store_for,peon,0).sector)
assert_equal(:ok,a.order(:stop,[peon.id]))
mill=w.send(:create,0,:mill,2)
assert_equal(:ok,a.order(:research,[mill.id],:shafts))
rts::Development::TECH.fetch(:shafts).last.times { w.step }
assert([a,b].all? { |s| s.technologies[:known].include?(:shafts) })
assert(!c.technologies[:known].include?(:shafts))
# A grouped foundation uses one price and one site even above a normal wire page.
builders=79.times.map { w.send(:create,0,:worker,2).id }+[peon.id]
net=rts::Match.new(w,%w[A B C])
before=a.summary.values_at(:gold,:wood)
ids=rts::Match.wire_ids(:build,builders,[:farm,2])
assert_equal(builders,rts::Match.expand_ids(ids))
assert_equal('ok',net.receive('A',{'n'=>a.summary[:sequence]+1,'cmd'=>'build','ids'=>ids,'target'=>['farm',2]}).last)
farm=a.roster.select { |r| r[1]==:farm && r[4] }.map(&:first)
assert_equal(1,farm.size)
assert_equal(farm*builders.size,a.roster.select { |r| builders.include?(r[0]) }.map { |r| r[5][1] })
assert_equal(:ok,a.order(:cancel_job,farm)); assert_equal(before,a.summary.values_at(:gold,:wood))
assert(a.order(:cancel_job,farm)!=:ok); assert_equal(before,a.summary.values_at(:gold,:wood))
field=rts::World.new(map:land,starts:[0,8],deposits:{},workers:1)
friend=rts::Seat.new(field,0); enemy=rts::Seat.new(field,1)
guard=field.send(:create,0,:infantry,3); guard.plot=rts::Terrain::CENTER
assert_equal(:ok,friend.order(:block,[guard.id],[3,4]))
field.step
assert(field.map.passable?(3,4,1),'The remote end was blocked before the defender got there')
100.times { field.step; break unless field.map.passable?(3,4,1) }
assert(!field.map.passable?(3,4,1) && field.map.passable?(3,4,0))
assert_equal(:ok,friend.order(:stop,[guard.id])); assert(field.map.passable?(3,4,1))
field.send(:kill,guard)
mage=field.send(:create,0,:mage,3); mage.plot=rts::Terrain.point(-45,0)
field.send(:share_tech,0,:storm)
target=rts::Terrain.point(42,0); objective=field.send(:create,1,:farm,4); objective.plot=target
before=objective.hp
assert_equal(:ok,friend.order(:cast,[mage.id],[:storm,4,target]))
assert_equal(before,objective.hp)
assert_equal(:cast,mage.order.first)
160.times { field.step; break if mage.order.nil? }
assert(mage.order.nil?)
64.times { field.step }
assert((before-objective.hp-2.0).abs<0.01,"A fifteen-second field should inflict two hit points at harm level one, got #{before-objective.hp}")
drake=field.send(:create,0,:dragon,0); drake.hp-=3; initial=drake.hp
4.times { field.step }; assert(drake.hp>initial,'A wounded dragon should regenerate between battles')
# A real 16-seat battlefield; saturate one visible square with objects and measure
# each actual response shape, including the transport envelope and player names.
id=rts::OriginalLayouts::SEATS.find { |_,(_,max)| max==16 }.first
wide=rts::World.new(**rts::Scenarios.skirmish(id,16,seed:19))
names=16.times.map { |i| "player#{i}" }; game=rts::Match.new(wide,names)
here=wide.owned(0).first[2]
16.times { |i| wide.send(:create,i,:archer,here) }
view=game.view(names[0],sector:here); last=view.fetch('last')
replies=(0..last).map { |page| ['sector',game.view(names[0],sector:here,page:page)] }
replies+=['hello','technology','units','factory'].map { |key| [key,game.query(names[0],key, key=='units' ? [0,0] : wide.owned(0).first[0])] }
sizes=replies.filter_map do |op,data|
  next unless data
  assert(data.fetch('rows').is_a?(Array)) if op=='sector'
  body={'request'=>12340,'client'=>'0'*16,'reply'=>op,'data'=>data}
  GameRoomRealtime::Protocol.encode(match:'m'*96,epoch:'a'*32,sequence:12340,kind:'event',body:body).bytesize
end
assert(!view.fetch('objects').empty? && last>1)
puts "Real movement, allied delivery/research, one 80-worker site/refund, 16-seat battlefield; largest complete packet #{sizes.max} bytes."

