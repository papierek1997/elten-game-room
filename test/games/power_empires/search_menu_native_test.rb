require_relative '../../support/duck_challenge_native'
require_relative '../../../lib/power_empires/playfield'
require_relative '../../../lib/power_empires/commander'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
r=GameRoomPowerEmpires
w=r::World.new(map:r::Terrain.new(4,1,types:[:plain]*4,passages:[[0,1],[1,2],[2,3]]),starts:[0,3],
  deposits:{},workers:1,seed:3)
seat=r::Seat.new(w,0)
said=[]; menus=[]
field=r::Playfield.new(seat,announce:->(s){said<<s},choose:->(title,items){menus<<[title,items];items.size-1},
  objective:->{''},confirm:->(*){true})
view=field.instance_variable_get(:@view)
units=%i[infantry archer].map { |kind| w.send(:lent_unit,0,kind,0) }
view.directory_select(units.map(&:id))
driver=DuckChallengeNativeDriver.new
form=GameRoomUI::Form.new([field.grid],quiet:true)
60.times do
  driver.frame(form,[]);driver.frame(form,driver.tap(65))
  break if field.instance_variable_get(:@chosen_order)&.first==:search
end
assert_equal(:search,field.instance_variable_get(:@chosen_order)&.first)
driver.frame(form,[]);driver.frame(form,driver.tap(13))
assert(units.all? { |u| u.order&.first==:search },'Enter did not start searching')
assert_equal(1,units.map { |u| u.order[1] }.uniq.size,'Mixed selection split into separate searches')
assert(said.last.include?('Search for the enemy'),said.last)
field.send(:choose_worker_behavior)
assert_equal('Behavior',menus.last.first)
assert_equal('Enable repeated searches',menus.last.last.last)
assert(units.all? { |u| seat.automation_flags(u.id)[3] },'Repetition was not enabled')
assert(units.all? { |u| u.order&.first==:search },'Changing behavior interrupted the search')

alerts=r::Alerts.new
alerts.ingest([[0,:search_blocked,1,nil,1]],tick:0)
assert(r::Alerts::CHANNELS[:alerts].include?(:search_blocked),'Blocked search missing from Alerts')
assert(r::Alerts::CHANNELS[:combat].include?(:search_blocked),'Blocked search missing from Combat')
puts 'Native search: A/Enter issues one mixed group, Behavior toggles repetition without stopping, blocked-route alert is classified.'
