# frozen_string_literal: true
require_relative '../../../lib/power_empires/hosted_match'
require_relative '../../../games/base'
require_relative '../../../games/power_empires'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
include GameRoomPowerEmpires

def still(minutes,speed:1,fight:false)
  w=World.new(map:Terrain.new(6,1,types:[:plain]*6,passages:(0...5).map { |i| [i,i+1] },sector_width:12),starts:[0,5],
    deposits:{},workers:1,seed:4,gold:0,wood:0,objective:->(*) {nil})
  w.enable_time_pressure(minutes,speed)
  if fight
    # Two towers of strength that cannot finish each other quickly.
    [0,1].each { |seat| u=w.send(:lent_unit,seat,:infantry,2); u.hp=1_000_000 }
  end
  w
end
def notices(w,seat=0); w.take_events(seat).map { |row| row[1] }; end

# Off by default, and then no battle is ever cut short.
game=GameRoomGames::PowerEmpires.new
assert_equal(0,game.default_options['time_pressure'])
assert(!game.notification_option_keys(game.default_options).include?('time_pressure'))
assert(game.notification_option_keys(game.default_options.merge('time_pressure'=>10)).include?('time_pressure'))
w=still(0); 6000.times { w.step }
assert_equal(nil,w.outcome)

# Real minutes: the same period takes twice as many steps at double speed.
{0.5=>120,1=>240,2=>480,4=>960}.each do |speed,minute|
  w=still(5,speed:speed)
  warned=nil
  (6*minute+5).times { w.step; warned||=w.tick if notices(w).include?(:stalemate_warning); break if w.outcome }
  assert_equal([:draw,5*minute],[w.outcome,w.tick-w.instance_variable_get(:@pressure_since)],"speed #{speed}")
  assert_equal(minute,w.tick-warned)
end

# A fight, even without losses, or a delivery starts the period again.
w=still(5,fight:true); 3000.times { w.step }
assert_equal(nil,w.outcome,'The battle ended during a fight')
w=still(5); 1100.times { w.step }
w.instance_variable_get(:@scores)[1][6]+=1
400.times { w.step }
assert_equal(nil,w.outcome)
1100.times { w.step }
assert_equal(:draw,w.outcome)

# The rule belongs to the match: a successor reaches the same draw.
config={match_id:'pressure',layout: :crossroads,seed:3,accounts:%w[A B],time_pressure:5}
source=HostedMatch.new(**config,owner:'A'); 900.times { source.step }
source.hold_for('B'); image=source.transfer(recipient:'B',confirmed_owner:'B')
receiver=HostedMatch::Receiver.new(old_owner:'A',viewer:'B')
image.parts.times { |i| receiver.accept(sender:'A',confirmed_owner:'B',packet:image.part(i)) }
assert_raises(HostedMatch::Invalid) { receiver.recover(confirmed_owner:'B',**config.merge(time_pressure:10)) }
copy=receiver.recover(confirmed_owner:'B',**config)
nil until copy.restore_step(budget:256)
assert_equal(source.world.instance_variable_get(:@pressure_since),copy.world.instance_variable_get(:@pressure_since))

# Sail, surface, unload and dive in one go. Surface also works at once,
# without stopping the vessel or clearing its journey.
map=Terrain.new(6,2,types:[:plain]*6+[:sea]*6,passages:(6...11).map { |s| [s,s+1] })
w=World.new(map:map,starts:[0,5],public_seats:2,deposits:{},workers:1,seed:1,gold:500,wood:500)
s=Seat.new(w,0)
sub=w.send(:lent_unit,0,:submarine,7); rider=w.send(:lent_unit,0,:infantry,1); w.send(:board_rider,sub,rider)
assert_equal(:ok,s.order(:move,[sub.id],9))
[[:surface,nil],[:unload,3],[:submerge,nil]].each { |kind,target| assert_equal(:ok,s.order(:modified,[sub.id],[kind,target,1]),kind.to_s) }
assert_equal([:submerged,:submerge],s.fleet_status(sub.id).values_at(:depth,:next_depth))
400.times { w.step }
assert_equal([nil,3,:submerged],[rider.aboard,rider.sector,s.fleet_status(sub.id)[:depth]])
assert(!notices(w).include?(:queue_failed))
assert_equal(:ok,s.order(:move,[sub.id],6))
assert_equal(:ok,s.order(:modified,[sub.id],[:move,8,1]))
2.times { w.step }
assert_equal(:ok,s.order(:surface,[sub.id]))
assert_equal([[:move,6],1],[sub.order,w.instance_variable_get(:@order_queues)[sub.id].size])
8.times { w.step }
assert_equal(:surfaced,sub.depth_state)
assert_equal(:ok,s.order(:stop,[sub.id]))
assert_equal([nil,nil],[sub.order,w.instance_variable_get(:@order_queues)[sub.id]])

# Healing is heard once per tenth of health.
w=still(0); w.audio_listener(0,1)
w.send(:lent_unit,0,:priest,1)
patient=w.send(:lent_unit,0,:infantry,1); full=w.maximum_health(patient); patient.hp=full*0.45
sounds=0
4000.times { w.step; sounds+=w.take_activity(0).count { |row| row[1]==:healed } }
assert_equal([full,6],[patient.hp,sounds])

# Heavy fire disturbs vehicles, not dragons.
w=still(0)
dragon=w.send(:lent_unit,0,:dragon,2); gunship=w.send(:lent_unit,0,:gunship,2); archer=w.send(:lent_unit,1,:archer,2)
weapon=w.instance_variable_get(:@weapons)[:archer]
80.times { [dragon,gunship].each { |target| w.send(:record_incoming,archer,target,weapon) } }
assert_equal(1.0,w.send(:platform_accuracy,dragon,passenger:false))
assert(w.send(:platform_accuracy,gunship,passenger:false)<1.0)
puts 'Table decisions: optional draw in real time, no draw while fighting, queued depth orders, healing by tenths and dragon accuracy passed.'
