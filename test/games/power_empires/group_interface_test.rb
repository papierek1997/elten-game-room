# frozen_string_literal: true
require_relative '../../support/background_help_native'
require_relative '../../support/assertions'
require_relative '../../../lib/game_layout'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../../lib/power_empires/match'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
land=r::Terrain.new(6,1,types:[:plain]*6,passages:(0...5).map { |s| [s,s+1] })
w=r::World.new(map:land,starts:[0,5],deposits:{1=>[20,0]},workers:1,gold:500,wood:500)
s=r::Seat.new(w,0)
make=->(kind,sq,side=0){w.send(r::World::TROOPS.key?(kind) ? :lent_unit : :create,side,kind,sq)}
archers=[make.call(:archer,0),make.call(:archer,1),make.call(:archer,2)]
foot=make.call(:infantry,1)
enemy=make.call(:infantry,1,1)
make.call(:mill,0); make.call(:tower,0)
said=[]
field=r::Playfield.new(s,announce:->(msg){said<<msg},choose:->(*){nil},objective:->{''},confirm:->(*){true})
g=field.grid
view=field.instance_variable_get(:@view)
driver=$native_tutorial_driver=BackgroundHelpNativeDriver.new
chat=EditBox.new('Chat')
form=GameRoomUI::Form.new([g,chat],program:Object.new,quiet:true)
# The actual battle also installs table/history bindings. Testing a bare
# grid previously missed Ctrl+T being consumed by the game-duration handler.
form.extend(GameRoomLayout::ShortcutFormBehavior)
form.extend(r::MapTabRouting)
form.game_shortcut_fields=[g]
form.game_shortcut_signatures=[['t',[:control]]]
table_hits=0
form.on(:key_t) do
  next unless GameRoomUI.modifiers_when_pressed(form,:t)==[:control]
  table_hits+=1
  EltenAPI::KeyboardState.clear_current_frame
end
form.instance_variable_set(:@wait,true)
driver.root=form
press=->(*keys){driver.keys=[keys,[]];2.times { driver.tick(form);form.update }}
press.call(17,84)
assert_equal([0,archers.map(&:id),0],[table_hits,view.selection.map(&:first),field.cursor_sector],'Ctrl+T on the battle map')
assert_equal('You control 3 units: archers. Sectors: 3',said.last)
press.call(39)
cell=g.cell_label
assert(cell.include?('Enemies: Infantry') && cell.include?('Your units:') && cell.include?('Gold'),cell)
press.call(71)
assert_equal([archers[1].id],view.selection.map(&:first))
press.call(17,71)
assert_equal(archers.map(&:id),view.selection.map(&:first))
form.index=1
press.call(17,84)
assert_equal(1,table_hits,'Table keys outside the map must not be intercepted')
form.index=0
press.call(17,16,83)
assert(view.selection.any? { |row| row[1]==:worker } && view.selection.any? { |row| row[1]==:infantry },'Mixed troop selection incomplete')
choice=view.actions.find { |op,arg,_| op==:upgrade && arg==:dark_archer }
assert(choice,'The archer upgrade disappeared in a mixed selection')
assert_equal(archers.map(&:id),choice.last)
before=s.summary.values_at(:gold,:wood)
cost=r::TechTree.upgrade_cost(:archer,:dark_archer)
assert_equal(:ok,view.execute(choice))
assert_equal(before.zip(cost).map { |v,c| v-c*3 },s.summary.values_at(:gold,:wood))
assert_equal(:infantry,foot.kind)
assert(!view.actions.any? { |op,arg,_| op==:upgrade && arg==:dark_archer },'Upgrade offered twice')
assert(view.actions.any? { |op,arg,ids| op==:cancel_job && arg==:upgrade && ids==archers.map(&:id) },'Missing upgrade cancellation')
wire=r::Match.new(w,%w[A B])
bad={'cmd'=>'cancel_job','ids'=>[archers[0].id,enemy.id],'target'=>'upgrade','n'=>s.summary[:sequence]+1}
assert_equal('selection',wire.receive('A',bad).last)
assert_equal('unavailable',wire.receive('A',bad.merge('ids'=>[archers[0].id],'target'=>'construction','n'=>s.summary[:sequence]+1)).last)
assert_equal('ok',wire.receive('A',bad.merge('ids'=>archers.map(&:id),'n'=>s.summary[:sequence]+1)).last)
assert_equal(before,s.summary.values_at(:gold,:wood))
# A player needs time to choose a destination or press Enter. Losing one
# performer after hearing A must not prevent the rest from acting.
view.directory_select(archers.map(&:id))
100.times do
  field.dispatch(:next_order)
  break if field.instance_variable_get(:@chosen_order)&.first(2)==[:upgrade,:dark_archer]
end
assert_equal([:upgrade,:dark_archer],field.instance_variable_get(:@chosen_order).first(2))
w.send(:kill,archers.last)
field.dispatch(:validate)
assert_equal(2,s.roster.count { |r| r[5]&.first(2)==[:upgrade,:dark_archer] }) # progress follows the target
view.directory_select([foot.id]);field.dispatch(:unit_status)
field.dispatch(:immersion);assert(field.instance_variable_get(:@immersed),'First Ctrl+Space enters immersion')
before_repeat=said.size
field.dispatch(:immersion)
assert(field.instance_variable_get(:@immersed) && said.size==before_repeat,'Ctrl+Space is idempotent; a repeated key never switches or speaks again')
field.dispatch(:escape_map);assert(!field.instance_variable_get(:@immersed),'Escape returns to the map')
# Space reads status, but must not take the cursor off the intended destination.
view.goto(4)
100.times do
  field.dispatch(:next_order)
  break if field.instance_variable_get(:@chosen_order)&.first==:move
end
assert_equal(:move,field.instance_variable_get(:@chosen_order).first)
field.dispatch(:unit_status)
assert_equal(4,view.sector)
field.dispatch(:validate)
assert_equal([:move,4],s.roster.find { |row| row.first==foot.id }[5])
# In map mode Space selects a sector without pinning the ears to one exact
# unit. In first person the listener stays with that unit even while aiming.
mix=Struct.new(:listener_point,:immersed,:heading).new
field.instance_variable_set(:@soundscape,mix)
view.directory_select([foot.id]);field.dispatch(:unit_status)
assert_equal(nil,mix.listener_point)
field.dispatch(:immersion)
assert_equal([foot.sector,foot.plot],[field.listener_sector,mix.listener_point])
previous_focus=$activecontrols
begin
  $activecontrols=[chat]
  foot.plot=r::Terrain.point(9,-11)
  s.define_singleton_method(:revision) { 7 }
  s.define_singleton_method(:take_receipts) { [] } # asynchronous-seat contract
  s.define_singleton_method(:take_notices) { [] }
  s.define_singleton_method(:notice_tick) { 0 }
  field.remote_frame(audible:false)
  assert(mix.listener_point!=foot.plot,'A silent background frame must not act like the player is listening')
  field.remote_frame(audible:true)
  assert_equal(foot.plot,mix.listener_point,'A silent frame must not consume the first audible update at the same revision')
ensure
  $activecontrols=previous_focus
end
view.goto(4)
assert_equal([4,foot.sector],[field.cursor_sector,field.listener_sector])
field.dispatch(:escape_map)
assert_equal([4,nil],[field.listener_sector,mix.listener_point])
field.dispatch(:zoom)
assert_equal([r::Terrain::CENTER,r::Terrain.point(0,13)],[view.aim,mix.listener_point])
field.dispatch(:zoom)
building=s.roster.find { |row| row[1]==:mill }.first
view.directory_select([building]);field.dispatch(:immersion)
assert_equal(s.owned_point(building),mix.listener_point)
field.dispatch(:escape_map);field.dispatch(:clear);field.dispatch(:immersion)
assert(field.instance_variable_get(:@immersed) && mix.listener_point.nil?,'Empty first-person view stays at the map position')
field.dispatch(:escape_map);assert(!field.instance_variable_get(:@immersed),'Escape leaves first-person mode even with no unit')
puts 'Native battle form: map vs table Ctrl+T, global and local groups, contents, mixed orders, cost and wire cancellation passed.'
