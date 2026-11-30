require_relative '../../../lib/sound_rts/battle'
require_relative '../../support/sound_rts_player'
require_relative '../../support/assertions'
include GameRoomTest::Assertions
time=0.0
winners=[]
b=GameRoomRTS::Battle.campaign(0,clock: -> {time},finished: ->(side){ winners << side })
s=b.seat(0)
view=Object.new
notices=[]
view.define_singleton_method(:receive_notices) { |events,**opts| notices<<[events,opts] }
b.listen(0,field:view)
assert_equal(0,b.frame)
time=86400.0
assert_equal(4,b.frame(background:true))
assert_equal(false,notices.last[1][:audible])
assert_equal(4,b.world.tick)
SoundRTSPlayer.new(b.world,-> { time+=0.25; b.frame }).frontier
assert_equal([0],winners)
assert_equal(0,b.frame)
b.close
bot=GameRoomRTS::Battle.skirmish(layout: :crossroads,accounts:%w[Host Rival],bots:{1=>:normal})
assert_equal(2,bot.world.seats)
bot.close
[0.5,1,2,4].each do |speed|
  now=0.0
  battle=GameRoomRTS::Battle.campaign(0,clock:->{now},speed:speed)
  battle.frame
  32.times { now+=1.0/16; battle.frame }
  assert_equal((8*speed).to_i,battle.world.tick)
  now+=600
  assert_equal(4,battle.frame)
  battle.close
end
begin
  GameRoomRTS::Battle.campaign(0,speed:0)
  raise 'Unsupported room speed accepted'
rescue ArgumentError
end
puts 'Sound RTS: campaign wall clock, no runaway catch-up, background notices and a single final result passed.'
