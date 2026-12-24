# encoding: UTF-8
# frozen_string_literal: true
require_relative '../../support/background_help_native'
require EltenTestHost.file('src/ui/controls/grid_box.rb')
Object.send(:remove_const,:GridBox) if defined?(GridBox) && GridBox!=EltenAPI::Controls::GridBox
GridBox=EltenAPI::Controls::GridBox unless defined?(GridBox)
%w[playfield hosted_match remote_seat].each { |name| require_relative "../../../lib/power_empires/#{name}" }
require_relative '../../support/assertions'
singleton_class.prepend(GameRoomTest::Assertions)
include GameRoomPowerEmpires

# Situations in which a screen-reader player used to hear nothing, or a
# reason that was not true.
def playfield(world,automatic=[])
  said=[]
  field=Playfield.new(Seat.new(world,0),announce:->(line) { said<<line },announce_automatically:->(line) { automatic<<line },
    objective:->{''},choose:->(*_) {nil},confirm:->(_) {true},introduction:false)
  [field,said]
end
def coast
  map=Terrain.new(6,2,types:[:plain]*6+[:sea]*6,passages:(6...11).map { |s| [s,s+1] })
  World.new(map:map,starts:[0,5],public_seats:2,deposits:{},workers:1,seed:1,gold:500,wood:500)
end
def chosen(field); field.instance_variable_get(:@chosen_order); end

# History leaves the chosen order alone; Enter without one gives a hint.
world=coast; field,said=playfield(world)
field.dispatch(:worker_one)
field.dispatch(:validate)
assert_equal('Choose an order with A first.',said.last)
field.receive_notices([[0,:researched,0,:steel,1]],tick:0)
field.dispatch(:next_order)
order=chosen(field)
assert(order)
field.dispatch(:older_alert)
assert_equal('Research complete: Steel weapons.',said.last)
assert_equal(order,chosen(field))

# Survivors of a surfaced submarine are counted with their landing place.
automatic=[]; world=coast; field,_=playfield(world,automatic)
submarine=world.send(:lent_unit,0,:submarine,8); submarine.depth_state=:surfaced
submarine.plot=Terrain.point(0,-48)
6.times { world.send(:board_rider,submarine,world.send(:lent_unit,0,:infantry,2)) }
world.take_events(0)
field.dispatch(:prev_type6); field.dispatch(:health)
world.send(:kill,submarine)
saved=world.roster(0).count { |row| row[1]==:infantry }
40.times { field.receive_notices(world.take_events(0),tick:world.tick); world.step }
assert_equal(1,automatic.count("Submarine sunk. Reached the shore at C1: #{saved} of 6."),automatic.inspect)

# Following a unit ends aloud when it is lost.
automatic=[]; world=coast; field,said=playfield(world,automatic)
soldier=world.send(:lent_unit,0,:infantry,1)
field.instance_variable_get(:@view).directory_select([soldier.id])
field.dispatch(:follow)
world.send(:kill,soldier,silent:true); world.step; field.follow_frame
assert(automatic.include?('Stopped following.'))

# The owner hears a lost building even when it gave the only sight there.
[60,3].each do |health|
  map=Terrain.new(12,1,types:[:plain]*12,passages:(0...11).map { |s| [s,s+1] })
  world=World.new(map:map,starts:[0,11],deposits:{},workers:1,public_seats:2)
  farm=world.send(:create,0,:farm,6); farm.hp=health
  4.times { world.send(:lent_unit,1,:catapult,6).plot=farm.plot }
  world.audio_listener(0,6)
  heard=[]
  400.times { world.step; heard.concat(world.take_activity(0).map { |row| row[1] }) }
  assert_equal(1,heard.count(:collapse),health.to_s)
  assert(heard.include?(:attack_alert))
end

# A partly accepted order of more than 64 units is not a missing route.
match=HostedMatch.new(match_id:'chunks',layout:'jl5',seed:5,accounts:%w[Alice Bob],owner:'Alice'); world=match.world
at=world.owned(0)[0][2]
soldiers=70.times.map { world.send(:lent_unit,0,:infantry,at).id }
water=world.map.types.each_index.find { |s| world.map.occupiable?(s,:water) }
boat=world.send(:lent_unit,0,:boat,water).id
goal=world.map.adjacent(at).find { |s| world.map.next_step(at,s,:land,0) }
assert_equal(:partial,Controls.new(match.seat(0)).send(:submit_chunks,:move,soldiers+[boat],goal))
assert_equal(:route,Controls.new(match.seat(0)).send(:submit_chunks,:move,[boat],goal))

# Every refusal and confirmation can cross the wire.
assert_equal(:construction,RemoteSeat::SYMBOLS['construction'])
%w[vehicle_busy no_passengers no_crew].each do |status|
  assert_equal(status.to_sym,RemoteSeat::STATUS[status])
  assert(field.send(:problem,status.to_sym)!=field.send(:problem,:unavailable))
end

# Observers learn who capitulated, and nothing private with it.
watched=HostedMatch.new(match_id:'fates',layout: :crossroads,seed:3,accounts:%w[A B],owner:'A',spectators:true)
watched.seat(1).order(:resign,[]); 2.times { watched.step }
hello=watched.query('Guest','hello',nil)
assert_equal([nil,:surrender],hello['fates'])
assert((hello.keys & %w[economy units notes]).empty?)

# The ground stays open to a defeated player.
%i[next_resources prev_scouted next_unexplored next_enemy toggle_bell useful_target].each do |key|
  assert(ParticipantField::OBSERVER_MAP_KEYS.include?(key),key.to_s)
end
puts 'Feedback gaps: hints, history, rescue, following, lost buildings, partial orders, refusals and public fates passed.'
