# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions

r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),starts:[0,3],
  deposits:{},workers:1,gold:2000,wood:2000)
seat=r::Seat.new(w,0)
said=[]
field=r::Playfield.new(seat,announce:->(s){said<<s},objective:->{''},choose:->(*){nil},confirm:->(*){false})
view=field.instance_variable_get(:@view)
driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
form=GameRoomUI::Form.new([field.grid],program:Object.new,quiet:true)
form.instance_variable_set(:@wait,true)
driver.root=form
press=->(*keys){driver.keys=[keys,[]];2.times {driver.tick(form);form.update}}

# A paid project must not come back as an unavailable order, even at
# another laboratory, while paused, or behind the current research.
mill,second=2.times.map { w.send(:create,0,:mill,0) }
field.dispatch(:clear)
view.directory_select([mill.id])
press.call(65)
assert_equal([:research,:shafts],field.instance_variable_get(:@chosen_order).first(2))
press.call(13)
press.call(65)
assert_equal([:research,:leathers],field.instance_variable_get(:@chosen_order).first(2))
press.call(13)
press.call(65)
press.call(13)
assert_equal([:shafts,:leathers,:longbows],seat.roster.assoc(mill.id)[5][2])
assert_equal({},w.technologies(1)[:researching])
assert_equal([],w.technologies(1)[:ordered_research])
hidden=->(building,projects) do
  view.directory_select([building.id])
  orders=view.actions
  assert(orders.none? { |op,t,_| op==:research && projects.include?(t) },'Paid project offered for purchase')
  inactive=field.send(:unavailable_plans,orders)
  assert(inactive.none? { |_,(op,t),_| op==:research && projects.include?(t) },"Queued research reappeared: #{inactive.inspect}")
end
[mill,second].each { |building| hidden.call(building,%i[shafts leathers longbows]) }
view.directory_select([mill.id])
press.call(17,65)
assert_equal(nil,field.instance_variable_get(:@chosen_order))
press.call(16,65)
assert_equal([:cancel_job,:research],field.instance_variable_get(:@chosen_order).first(2))
press.call(13)
assert_equal([:shafts,:leathers],seat.roster.assoc(mill.id)[5][2])
press.call(65)
assert_equal([:research,:longbows],field.instance_variable_get(:@chosen_order).first(2))
assert_equal(:ok,seat.order(:pause_research,[mill.id]))
hidden.call(second,%i[shafts leathers])
assert(view.actions.include?([:research,:longbows,[second.id]]),'Cancelled research was not restored in a second mill')
w.send(:kill,mill)
assert_equal(%i[shafts leathers longbows],view.actions.select { |o| o.first==:research }.map { |o| o[1] })
# All research facilities use the same filter. Include a production queue
# with a recruit ahead of research, which has no active lab progress yet.
w.send(:create,0,:castle,0)
w.send(:create,0,:farm,0)
w.send(:share_tech,0,:shafts)
labs=r::Development::TECH.values.map(&:first).uniq.to_h { |kind| [kind,w.send(:create,0,kind,0)] }
assert_equal(:ok,seat.order(:train_once,[labs.fetch(:temple).id],:priest))
labs.each do |kind,lab|
  view.directory_select([lab.id])
  techs=view.actions.filter_map { |op,t,_| t if op==:research }
  assert(!techs.empty?,"No available research at #{kind}")
  techs.each { |tech| assert_equal(:ok,seat.order(:research,[lab.id],tech)) }
  hidden.call(lab,techs)
  assert(view.actions.include?([:cancel_job,:research,[lab.id]]),"Missing cancellation at #{kind}")
  assert_equal(:ok,seat.order(:cancel_job,[lab.id],:research))
  assert_equal([techs.last],view.actions.filter_map { |op,t,_| t if op==:research })
end
puts 'Research menu: all facilities, queue visibility, cancellation and reordering passed.'
