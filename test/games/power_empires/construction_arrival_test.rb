# frozen_string_literal: true
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../../lib/power_empires/mission_journal'
require_relative '../../../lib/power_empires/campaign'
require_relative '../../../lib/power_empires/controls'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
R=GameRoomPowerEmpires
NORTH=R::Terrain.point(0,-35)
SOUTH=R::Terrain.point(0,35)
EAST=R::Terrain.point(35,0)
def game
  plots=Array.new(9) { R::Terrain::DEFAULT_PLOTS.dup }; plots[4]=[NORTH,EAST,SOUTH]
  map=R::Terrain.new(3,3,types:[:plain]*9,passages:[[6,7],[7,4],[4,5],[5,2]],plots:plots)
  w=R::World.new(map:map,starts:[6,2],deposits:{},gold:1000,wood:1000,workers:1,objective:->(*) { nil })
  scout=w.send(:create,0,:worker,7)
  w.owned(0).each { |id,kind| w.instance_variable_get(:@entities)[id].auto_gather=false if kind==:worker }
  [w,R::Seat.new(w,0),scout]
end
def wait_site(w,id)
  500.times { return w.instance_variable_get(:@entities)[id] if w.instance_variable_get(:@entities).key?(id); w.step }
  raise 'Worker never reached the site'
end
def plans(w); w.instance_variable_get(:@construction_plans); end

# The old first meadow is north; a worker approaching from the south picks
# south only after physically entering, without exposing a remote foundation.
w,s,u=game
before=s.summary.values_at(:gold,:wood)
assert_equal(:ok,s.order(:build,[u.id],[:farm,4]))
id=u.order[1]
assert_equal(0,s.roster.count { |r| r[1]==:farm })
assert_equal(before.map { |n| n-5 },s.summary.values_at(:gold,:wood))
assert_equal(3,w.survey(0,4)[:plots])
site=wait_site(w,id)
assert_equal(4,u.sector); assert_equal(SOUTH,site.plot)
assert(plans(w).empty?)
assert_equal([:build,id],u.order)

# Explicit points remain exact. A plot lost while travelling must refund,
# not silently move the requested building onto another meadow.
w,s,u=game
assert_equal(:ok,s.order(:build,[u.id],[:farm,4,NORTH]))
assert_equal(NORTH,wait_site(w,u.order[1]).plot)
w,s,u=game; before=s.summary.values_at(:gold,:wood)
s.order(:build,[u.id],[:farm,4,NORTH]); id=u.order[1]
w.send(:create,0,:farm,4,plot:NORTH)
200.times { w.step; break if plans(w).empty? }
assert(plans(w).empty?); assert(!w.instance_variable_get(:@entities).key?(id))
assert_equal(before,s.summary.values_at(:gold,:wood))
assert_equal(1,w.take_events(0).count { |e| e[1]==:queue_failed })

w,s,u=game; before=s.summary.values_at(:gold,:wood)
s.order(:build,[u.id],[:farm,4])
[NORTH,EAST,SOUTH].each { |p| w.send(:create,0,:farm,4,plot:p) }
200.times { w.step; break if plans(w).empty? }
assert(plans(w).empty?); assert_equal(before,s.summary.values_at(:gold,:wood))
w,s,u=game; before=s.summary.values_at(:gold,:wood)
s.order(:build,[u.id],[:farm,4]); w.map.barrier(7,4,:all)
w.step; assert(plans(w).empty?); assert_equal(before,s.summary.values_at(:gold,:wood))

# Two groups arriving on the same tick occupy distinct plots. A group owns
# one project, even if a later member is closer to a different free meadow.
w,s,u=game
v=w.send(:create,0,:worker,5); v.auto_gather=false
v.plot=R::Terrain.point(-50,0)
assert_equal(:ok,s.order(:build,[u.id,v.id],[:farm,4]))
id=u.order[1]
assert_equal(id,v.order[1]); assert_equal(EAST,wait_site(w,id).plot)
assert_equal(1,s.roster.count { |r| r[1]==:farm })
w,s,u=game
v=w.send(:create,0,:worker,7); v.auto_gather=false; v.plot=u.plot
s.order(:build,[u.id],[:farm,4]); a=u.order[1]
s.order(:build,[v.id],[:farm,4]); b=v.order[1]
assert(wait_site(w,a).plot!=wait_site(w,b).plot)

# Stop, death, allegiance change and boarding release only the departing
# worker's reservation; the last departure refunds once.
[:stop,:death,:convert,:board].each do |cause|
  w,s,u=game; v=w.send(:create,0,:worker,7); before=s.summary.values_at(:gold,:wood)
  s.order(:build,[u.id,v.id],[:farm,4])
  s.order(:stop,[u.id]); assert_equal(before.map { |n| n-5 },s.summary.values_at(:gold,:wood))
  case cause
  when :stop then s.order(:stop,[v.id])
  when :death then w.send(:kill,v)
  when :convert then w.send(:convert_entity,v,1)
  when :board then w.send(:board_rider,w.send(:create,0,:air_transport,7),v)
  end
  assert(plans(w).empty?,cause.to_s)
  assert_equal(before,s.summary.values_at(:gold,:wood),cause.to_s)
end

# Queued group construction pays once when its first worker starts it. A
# still-busy second member retains the project after the first is retasked.
w,s,u=game; v=w.send(:create,0,:worker,6); v.auto_gather=false
s.order(:move,[u.id],7); s.order(:move,[v.id],7)
s.order(:modified,[u.id,v.id],[:build,[:farm,4],1])
before=s.summary.values_at(:gold,:wood)
300.times { w.step; break if u.order&.first==:build || v.order&.first==:build }
first=[u,v].find { |a| a.order&.first==:build }; other=first==u ? v : u
id=first.order[1]
s.order(:stop,[first.id])
assert(plans(w).key?(id),'Queued colleague lost the reservation')
assert_equal(before.map { |n| n-5 },s.summary.values_at(:gold,:wood))
assert_equal(id,wait_site(w,id).id)
assert_equal(id,other.order[1])

# Removing the waiting member's queued job also releases the final share.
w,s,u=game; v=w.send(:create,0,:worker,6); v.auto_gather=false
s.order(:move,[u.id],7); s.order(:move,[v.id],7)
s.order(:modified,[u.id,v.id],[:build,[:farm,4],1])
300.times { w.step; break unless plans(w).empty? }
s.order(:stop,[u.id,v.id]); assert(plans(w).empty?)
assert_equal([1000,1000],s.summary.values_at(:gold,:wood))

# A queued build retains its own point. The next order is automatic and
# must not erase the first order's choice or reuse the same point.
w,s,u=game
view=R::Controls.new(s)
view.goto(4); view.directory_select([u.id])
view.object=[4,[:plot,NORTH]]
plan=->(kind) { view.actions.find { |op,arg| op==:build && arg.first==kind } }
assert_equal([:watchpost,4],plan.call(:watchpost)[1])
assert_equal(:ok,s.order(:move,[u.id],7))
assert_equal(:ok,view.execute(plan.call(:farm),flags:1))
assert_equal(nil,view.object)
assert_equal([:mill,4],plan.call(:mill)[1])
assert_equal(:ok,view.execute(plan.call(:mill),flags:1))
1200.times { w.step; break if s.roster.any? { |r| r[1]==:mill && !r[4] } }
projects=w.instance_variable_get(:@sites)[4].values.select(&:on_meadow)
assert_equal([:farm,:mill],projects.map(&:kind))
assert_equal(NORTH,projects.first.plot)
assert_equal(2,projects.map(&:plot).uniq.size)
assert(projects.none?(&:unfinished))

# If another worker took the indicated meadow, reject that order. A fresh
# order can use the nearest remaining plot without another Tab press.
w,s,u=game
view=R::Controls.new(s)
view.goto(4); view.directory_select([u.id])
view.object=[4,[:plot,NORTH]]
chosen=plan.call(:farm)
w.send(:create,0,:farm,4,plot:NORTH)
assert_equal(:site,view.execute(chosen))
assert_equal(nil,view.object)
assert_equal([:farm,4],plan.call(:farm)[1])
assert_equal(:ok,view.execute(plan.call(:farm)))
assert_equal(SOUTH,wait_site(w,u.order[1]).plot)

# Historical saves retain their old instant foundation and first-plot rule.
w,s,u=game; w.legacy_worker_rules!
s.order(:build,[u.id],[:farm,4])
assert_equal(NORTH,w.instance_variable_get(:@entities).fetch(u.order[1]).plot)

# An unfinished journey is reconstructed, not serialized as mutable objects.
config={match_id:'arrival-replay',layout: :crossroads,seed:51,accounts:%w[A B]}
host=R::HostedMatch.new(**config,owner:'A'); w=host.world; s=host.seat(0)
u=w.instance_variable_get(:@entities).fetch(s.roster.find { |r| r[1]==:worker }.first)
target=w.map.adjacent(u.sector).find { |n| w.send(:build_site?,n,:farm) && w.map.next_step(u.sector,n,:land,0) }
assert_equal(:ok,s.order(:build,[u.id],[:farm,target]))
5.times { host.step }
host.hold_for('B'); tx=host.transfer(recipient:'B',confirmed_owner:'B')
rx=R::HostedMatch::Receiver.new(old_owner:'A',viewer:'B')
tx.parts.times { |i| rx.accept(sender:'A',confirmed_owner:'B',packet:tx.part(i)) }
replay=rx.recover(**config,confirmed_owner:'B'); until replay.restore_step(budget:3); end
copy=replay.world
assert_equal(w.roster(0),copy.roster(0)); assert_equal(w.summary(0),copy.summary(0))
150.times { w.step; copy.step }
assert_equal(w.roster(0),copy.roster(0)); assert_equal(w.summary(0),copy.summary(0))
assert_equal(w.instance_variable_get(:@entities).values.map(&:plot),copy.instance_variable_get(:@entities).values.map(&:plot))

# Loading an old mission selects the previous rules before its first order,
# and saving it again retains that format rather than relabelling its history.
old=R::Campaign.open(0,seed:51)
old.journal.load(old.journal.snapshot.merge('format'=>5)); old.journal.advance
s=old.journal.controller
u=s.roster.find { |r| r[1]==:worker }
square=old.world.visible_sectors(0).find { |n| s.can_build?(:farm,n) }
assert_equal(:ok,s.order(:build,[u[0]],[:farm,square]))
100.times { old.step }
assert_equal(5,old.journal.snapshot['format'])
again=R::Campaign.open(0,seed:51); again.journal.load(old.journal.snapshot)
until again.journal.advance(budget:7); end
assert_equal(old.world.roster(0),again.world.roster(0))
assert_equal(old.world.summary(0),again.world.summary(0))
puts 'Arrival-based construction, explicit plots, shared reservations, cancellation, queues and replay verified.'
